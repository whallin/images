// Keeps only the node_modules packages the API can load: the closure of the packages main.js requires
// (webpack leaves every dependency external), the Prisma CLI (migrations) and the seed's imports, following
// dependencies, optionalDependencies and required (non-optional) peerDependencies. upstream's package.json is one for the
// whole monorepo, so the Angular client, Nx, Jest and friends are in node_modules too and are dropped here.
// Run from the api directory: node prune.mjs <extra root package>...
import fs from 'node:fs';
import path from 'node:path';

const api = process.cwd();
const nm = path.join(api, 'node_modules');
const read = (p) => JSON.parse(fs.readFileSync(path.join(p, 'package.json'), 'utf8'));
const exists = (p) => fs.existsSync(path.join(p, 'package.json'));

const pkgName = (spec) => spec.split('/').slice(0, spec.startsWith('@') ? 2 : 1).join('/');
const roots = new Set(process.argv.slice(2));
const main = fs.readFileSync(path.join(api, 'main.js'), 'utf8');
for (const m of main.matchAll(/require\(\s*["']([^"'./][^"']*)["']\s*\)/g)) roots.add(pkgName(m[1]));

const resolveFrom = (dir, name) => {
  for (let d = dir; ; d = path.dirname(d)) {
    const p = path.join(d, 'node_modules', name);
    if (exists(p)) return fs.realpathSync(p);
    if (path.dirname(d) === d) return null;
  }
};

const keep = new Set();
const visit = (dir) => {
  if (keep.has(dir)) return;
  keep.add(dir);
  const pj = read(dir);
  for (const field of ['dependencies', 'optionalDependencies']) {
    for (const dep of Object.keys(pj[field] ?? {})) {
      const r = resolveFrom(dir, dep);
      if (r) visit(r);
    }
  }
  // Required peers are loaded by the package (@nestjs/cache-manager needs cache-manager); optional ones are not.
  for (const dep of Object.keys(pj.peerDependencies ?? {})) {
    if (pj.peerDependenciesMeta?.[dep]?.optional) continue;
    const r = resolveFrom(dir, dep);
    if (r) visit(r);
  }
};
const missing = [];
for (const name of roots) {
  const r = resolveFrom(api, name);
  if (r) visit(r);
  else if (!name.startsWith('node:') && !/^[a-z_]+$/.test(name)) missing.push(name);
}
console.log(`roots: ${roots.size}, kept packages: ${keep.size}`);
if (missing.length) console.log(`required by main.js but not installed: ${missing.join(' ')}`);

let removed = 0;
const sweep = (dir) => {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.name === '.bin' || e.name === '.package-lock.json' || e.name === '.cache') {
      fs.rmSync(p, { recursive: true, force: true });
    } else if (e.name === '.prisma') {
      continue;
    } else if (e.name.startsWith('@')) {
      sweep(p);
      if (fs.readdirSync(p).length === 0) fs.rmdirSync(p);
    } else if (e.isDirectory() || e.isSymbolicLink()) {
      if (!keep.has(fs.realpathSync(p))) {
        fs.rmSync(p, { recursive: true, force: true });
        removed++;
      } else if (fs.existsSync(path.join(p, 'node_modules'))) {
        sweep(path.join(p, 'node_modules'));
      }
    }
  }
};
sweep(nm);
console.log(`removed ${removed} package directories`);

// Run in the deps stage from /app: keep only the node_modules packages the built server can reach. Roots are the
// bare imports in apps/remix/build/server (the Hono bundle and the React Router SSR bundle, whose node_modules
// are external), plus the Prisma CLI and client that entrypoint.mjs and the app load. The closure follows
// dependencies, optionalDependencies and installed peerDependencies. Everything else at the top level of
// node_modules (dev-only and feature-only packages that nothing imports) is deleted. Dot dirs (.prisma) and the
// @documenso workspace links are kept.
import { existsSync, readdirSync, readFileSync, rmSync, statSync } from 'node:fs';
import { join, dirname } from 'node:path';

const nm = 'node_modules';
const pkgOf = (spec) => {
  const p = spec.split('/');
  return spec.startsWith('@') ? p.slice(0, 2).join('/') : p[0];
};

const roots = new Set(['prisma', '@prisma/client', '@prisma/engines']);
const specRe = /(?:\bfrom\s*|\bimport\s*\(\s*|\brequire\s*\(\s*|\bimport\s+)["']([^"'./][^"']*)["']/g;
const walk = (dir) => {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const f = join(dir, e.name);
    if (e.isDirectory()) walk(f);
    else if (/\.(m?js|cjs)$/.test(e.name)) {
      for (const [, spec] of readFileSync(f, 'utf8').matchAll(specRe)) {
        if (!spec.startsWith('node:') && !spec.startsWith('@documenso/')) roots.add(pkgOf(spec));
      }
    }
  }
};
walk('apps/remix/build/server');

const keep = new Set();
const visit = (name) => {
  if (keep.has(name)) return;
  const dir = join(nm, name);
  if (!existsSync(join(dir, 'package.json'))) return; // node builtin, or an optional dependency not installed
  keep.add(name);
  const pkg = JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8'));
  for (const d of Object.keys({ ...pkg.dependencies, ...pkg.optionalDependencies, ...pkg.peerDependencies })) visit(d);
};
for (const r of roots) visit(r);

let removed = 0;
const rm = (name) => { rmSync(join(nm, name), { recursive: true, force: true }); removed++; };
for (const e of readdirSync(nm)) {
  if (e.startsWith('.') || e === '@documenso') continue;
  if (e.startsWith('@')) {
    for (const s of readdirSync(join(nm, e))) if (!keep.has(`${e}/${s}`)) rm(`${e}/${s}`);
    if (readdirSync(join(nm, e)).length === 0) rmSync(join(nm, e), { recursive: true });
  } else if (!keep.has(e)) rm(e);
}
console.log(`prune: ${roots.size} roots, ${keep.size} packages kept, ${removed} removed`);

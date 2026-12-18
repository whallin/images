// Replaces vulnerable copies of packages under node_modules with the fixed release from /fix/<name>-<version>.tgz
// (checksummed ADDs in the Dockerfile): every installed copy of that name with the same major (0.x: same
// minor window is not required, only < the fixed version) and a lower version. Then checks that every package
// it touched still finds all of its declared dependencies, so a fix that needs a new dependency fails the build
// instead of the server. /new/<name>-<version>.tgz packages (dependencies those fixes added) are
// installed first when absent.
// Run from the api directory.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const nm = path.join(process.cwd(), 'node_modules');
const cmp = (a, b) => {
  const x = a.split('-')[0].split('.').map(Number), y = b.split('-')[0].split('.').map(Number);
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] < y[i] ? -1 : 1;
  return 0;
};
const read = (d) => JSON.parse(fs.readFileSync(path.join(d, 'package.json'), 'utf8'));

const copies = new Map(); // name -> [dir]
const walk = (dir) => {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (!e.isDirectory() || e.name === '.bin' || e.name === '.prisma') continue;
    const p = path.join(dir, e.name);
    if (e.name.startsWith('@')) { walk(p); continue; }
    if (!fs.existsSync(path.join(p, 'package.json'))) continue;
    const name = read(p).name;
    if (!copies.has(name)) copies.set(name, []);
    copies.get(name).push(p);
    if (fs.existsSync(path.join(p, 'node_modules'))) walk(path.join(p, 'node_modules'));
  }
};
walk(nm);

const touched = [];
for (const f of fs.readdirSync('/fix').filter((n) => n.endsWith('.tgz'))) {
  const tmp = fs.mkdtempSync('/tmp/fix-');
  execFileSync('tar', ['-xzf', path.join('/fix', f), '-C', tmp, '--strip-components=1']);
  const fixed = read(tmp);
  for (const dir of copies.get(fixed.name) ?? []) {
    const cur = read(dir).version;
    if (cur.split('.')[0] !== fixed.version.split('.')[0] || cmp(cur, fixed.version) >= 0) continue;
    console.log(`${dir.slice(nm.length + 1)}: ${cur} -> ${fixed.version}`);
    for (const e of fs.readdirSync(dir)) if (e !== 'node_modules') fs.rmSync(path.join(dir, e), { recursive: true, force: true });
    fs.cpSync(tmp, dir, { recursive: true });
    touched.push(dir);
  }
}

// Dependencies a fixed release added: installed at the top level when the package is not there yet.
if (fs.existsSync('/new')) {
  for (const f of fs.readdirSync('/new').filter((n) => n.endsWith('.tgz'))) {
    const tmp = fs.mkdtempSync('/tmp/new-');
    execFileSync('tar', ['-xzf', path.join('/new', f), '-C', tmp, '--strip-components=1']);
    const name = read(tmp).name;
    const dir = path.join(nm, name);
    if (fs.existsSync(path.join(dir, 'package.json'))) continue;
    console.log(`${name}: added ${read(tmp).version}`);
    fs.mkdirSync(path.dirname(dir), { recursive: true });
    fs.cpSync(tmp, dir, { recursive: true });
    touched.push(dir);
  }
}

const resolves = (dir, name) => {
  for (let d = dir; ; d = path.dirname(d)) {
    if (fs.existsSync(path.join(d, 'node_modules', name, 'package.json'))) return true;
    if (path.dirname(d) === d) return false;
  }
};
let bad = 0;
for (const dir of touched) {
  const pj = read(dir);
  for (const dep of Object.keys(pj.dependencies ?? {})) {
    if (!resolves(dir, dep)) { console.error(`${pj.name}@${pj.version} needs ${dep}, which is not installed`); bad++; }
  }
}
if (bad) process.exit(1);

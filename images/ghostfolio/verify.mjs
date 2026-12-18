// Build-time check that pruning left every package main.js requires loadable: requires each one and fails on a
// MODULE_NOT_FOUND (a pruned dependency or peer). Other load errors are printed but ignored (some packages need
// the app's environment or a browser). Run from the api directory.
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';

const api = process.cwd();
const require = createRequire(path.join(api, 'main.js'));
const main = fs.readFileSync(path.join(api, 'main.js'), 'utf8');
const pkgName = (spec) => spec.split('/').slice(0, spec.startsWith('@') ? 2 : 1).join('/');
const specs = new Set(['@prisma/client', '@prisma/adapter-pg', 'pg', 'dotenv', 'dotenv-expand']);
for (const m of main.matchAll(/require\(\s*["']([^"'./][^"']*)["']\s*\)/g)) specs.add(m[1]);

let bad = 0;
for (const spec of specs) {
  if (spec.startsWith('node:') || !fs.existsSync(path.join(api, 'node_modules', pkgName(spec)))) continue;
  try {
    require(spec);
  } catch (e) {
    const missing = e.code === 'MODULE_NOT_FOUND' || e.code === 'ERR_MODULE_NOT_FOUND';
    console.log(`${missing ? 'MISSING' : 'load error (ignored)'} ${spec}: ${String(e.message).split('\n')[0]}`);
    if (missing) bad++;
  }
}
console.log(`checked ${specs.size} specifiers, ${bad} with missing modules`);
if (bad) process.exit(1);

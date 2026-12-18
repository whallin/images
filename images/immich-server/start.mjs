#!/usr/local/bin/node --no-warnings
// Replaces upstream bin/start.sh (bash) and bin/get-cpus.sh so the image needs no shell.
// Same behaviour: *_FILE secrets, CPU-based UV_THREADPOOL_SIZE, mimalloc via LD_PRELOAD, then exec of
// dist/main.js in place of this process (process.execve: no extra resident launcher). Also reachable as
// `immich-admin` (symlink), which runs the admin CLI quietly like upstream's `start.sh immich-admin`.
import { existsSync, readFileSync } from 'node:fs';
import { cpus } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { argv, env, execPath, exit } from 'node:process';

const serverHome = resolve(import.meta.dirname, '..');
const args = argv.slice(2);
if (basename(argv[1]) === 'immich-admin') {
  args.unshift('immich-admin');
}
const quiet = args[0] === 'immich-admin';
const log = (...message) => quiet || console.log(...message);

// Build metadata upstream sets with ENV; captured from the upstream image at build time.
try {
  for (const line of readFileSync('/etc/immich-build.env', 'utf8').split('\n')) {
    const at = line.indexOf('=');
    if (at > 0 && !(line.slice(0, at) in env)) {
      env[line.slice(0, at)] = line.slice(at + 1);
    }
  }
} catch {
  // optional
}

log(`Initializing Immich ${env.IMMICH_SOURCE_REF ?? ''}`);

const mimalloc = '/usr/lib/x86_64-linux-gnu/libmimalloc.so.3';
if (existsSync(mimalloc)) {
  env.LD_PRELOAD = mimalloc;
} else {
  console.error(`skipping libmimalloc - path not found ${mimalloc}`);
}

const readFileAndExport = (fileVar, name) => {
  let file = env[fileVar];
  if (!file && env.CREDENTIALS_DIRECTORY && existsSync(join(env.CREDENTIALS_DIRECTORY, name))) {
    file = join(env.CREDENTIALS_DIRECTORY, name);
  }
  if (file) {
    env[name] = readFileSync(file, 'utf8').replace(/\n+$/, '');
    delete env[fileVar];
  }
};
for (const name of ['DB_URL', 'DB_HOSTNAME', 'DB_DATABASE_NAME', 'DB_USERNAME', 'DB_PASSWORD', 'REDIS_PASSWORD']) {
  readFileAndExport(`${name}_FILE`, name);
}

// Container CPU limit (cgroup v2, then v1), else the processor count.
const cpuLimit = () => {
  const read = (path) => (existsSync(path) ? readFileSync(path, 'utf8').trim() : undefined);
  let quota, period;
  if (existsSync('/sys/fs/cgroup/cgroup.controllers')) {
    [quota, period] = (read('/sys/fs/cgroup/cpu.max') ?? '').split(' ');
    if (quota === 'max') {
      quota = undefined;
    }
  } else {
    quota = read('/sys/fs/cgroup/cpu/cpu.cfs_quota_us');
    period = read('/sys/fs/cgroup/cpu/cpu.cfs_period_us');
    if (quota === '-1') {
      quota = undefined;
    }
  }
  if (quota && period) {
    return Math.max(1, Math.floor(Number(quota) / Number(period)));
  }
  return (read('/proc/cpuinfo')?.match(/^processor/gm) ?? cpus()).length;
};
const cpuCores = Number(env.CPU_CORES || cpuLimit());
log(`Detected CPU Cores: ${cpuCores}`);
if (cpuCores > 4) {
  env.UV_THREADPOOL_SIZE = String(cpuCores);
}

const main = join(serverHome, 'dist/main.js');
if (!existsSync(main)) {
  console.error(`Error: ${main} not found`);
  exit(1);
}
process.execve(execPath, [execPath, ...(quiet ? ['--no-warnings'] : []), main, ...args], env);

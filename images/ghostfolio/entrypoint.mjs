// Replaces upstream's docker/entrypoint.sh (migrate, seed, start) without a shell or npx. Runs from
// /ghostfolio/apps/api: Prisma finds .config/prisma.ts there, which points at prisma/ and reads DATABASE_URL.
import { spawnSync } from 'node:child_process';

const run = (label, args) => {
  console.log(label);
  const { status, signal } = spawnSync(process.execPath, args, { stdio: 'inherit' });
  if (status !== 0) {
    console.error(`${label} failed (${status ?? signal})`);
    process.exit(1);
  }
};

run('Running database migrations', ['node_modules/prisma/build/index.js', 'migrate', 'deploy']);
run('Seeding the database', ['prisma/seed.mts']);
console.log('Starting the server');
await import('/ghostfolio/apps/api/main.js');

// Replaces upstream's docker/start.sh (migrate, then `node build/server/main.js`) without a shell or npx. Runs
// from /app/apps/remix, where the server reads public/ and build/client.
import { spawnSync } from 'node:child_process';
import { accessSync, constants } from 'node:fs';

// The Prisma schema requires a direct URL; without a connection pooler it is the same as the database URL.
process.env.NEXT_PRIVATE_DIRECT_DATABASE_URL ||= process.env.NEXT_PRIVATE_DATABASE_URL;

const cert = process.env.NEXT_PRIVATE_SIGNING_LOCAL_FILE_PATH;
if (cert && !process.env.NEXT_PRIVATE_SIGNING_LOCAL_FILE_CONTENTS) {
  try {
    accessSync(cert, constants.R_OK);
  } catch {
    console.warn(`Signing certificate ${cert} not found or not readable: the server starts, document signing will not work`);
  }
}

console.log('Running database migrations');
const { status, signal } = spawnSync(
  process.execPath,
  ['/app/node_modules/prisma/build/index.js', 'migrate', 'deploy', '--schema', '../../packages/prisma/schema.prisma'],
  { stdio: 'inherit' },
);
if (status !== 0) {
  console.error(`Database migrations failed (${status ?? signal})`);
  process.exit(1);
}

console.log('Starting Documenso');
await import('/app/apps/remix/build/server/main.js');

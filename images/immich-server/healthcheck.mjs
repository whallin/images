#!/usr/local/bin/node --no-warnings
// Replaces upstream bin/immich-healthcheck (bash + curl): same checks, no shell or curl needed.
import { env, exit } from 'node:process';

const log = (message) => {
  console.log(message);
};

if ((env.IMMICH_WORKERS_INCLUDE && !env.IMMICH_WORKERS_INCLUDE.includes('api')) || env.IMMICH_WORKERS_EXCLUDE?.includes('api')) {
  log('API worker excluded, skipping');
  exit(0);
}

const url = `http://${env.IMMICH_HOST || 'localhost'}:${env.IMMICH_PORT || 2283}/api/server/ping`;
try {
  const response = await fetch(url, { signal: AbortSignal.timeout(2000) });
  if (!response.ok) {
    throw new Error(`HTTP ${response.status}`);
  }
  if ((await response.text()) !== '{"res":"pong"}') {
    log("Fail: didn't reply with pong");
    exit(1);
  }
} catch (error) {
  log(`Fail: ${error.message}`);
  exit(1);
}

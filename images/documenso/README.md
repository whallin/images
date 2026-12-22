# documenso

[Documenso](https://github.com/documenso/documenso) 2.23.1 (AGPL-3.0; `packages/ee` is under the Documenso Commercial License), built from the release tag and published as `ghcr.io/whallin/documenso`. Replaces `documenso/documenso:v2.23.1`; no source patches. Needs PostgreSQL and a PKCS#12 signing certificate.

## Differences from upstream

- **Same build, glibc.** `turbo prune`, `npm ci`, `turbo run build --filter=@documenso/remix...`, then `npm ci --omit=dev` and `prisma generate --generator client` for the runtime tree, as upstream's Dockerfile, but on Debian instead of `node:24-alpine`. The glibc prebuilds of sharp, skia-canvas, @napi-rs/canvas, @node-rs/bcrypt and the Prisma engines are used.
- **`gcr.io/distroless/nodejs24-debian13:nonroot`** instead of Alpine: no shell, npm, npx or apk. UID/GID 65532 (upstream: `nodejs`, 1001). Working directory `/app/apps/remix`, as upstream.
- **`entrypoint.mjs` instead of `start.sh`.** `prisma migrate deploy` (the Prisma CLI's JS entry) and then `build/server/main.js` in the same process; `NEXT_PRIVATE_DIRECT_DATABASE_URL` defaults to `NEXT_PRIVATE_DATABASE_URL` as in upstream. A migration failure stops the container. `stop.mjs` is preloaded so `docker stop` ends it (Node as PID 1 ignores SIGTERM).
- **`NODE_ENV=production`** (upstream leaves it unset): React runs in production mode, logs are JSON instead of `pino-pretty`, embed presign tokens have a 5-minute minimum expiry.
- **No telemetry key baked in.** Upstream's image carries a PostHog key; this one has none (`DOCUMENSO_DISABLE_TELEMETRY` is still honoured).
- **Pruned.** Sourcemaps, typings, markdown, test/docs directories in `node_modules` and `build/`, plus upstream's own cuts (`react-email` CLI, esbuild). The docs and openpage-api apps are not built.
- **Left out:** `start.sh` banner, arm64, system fonts (upstream installs `font-freefont`; the app registers its own Caveat, Inter and Noto Sans fonts from `public/fonts`).

## Running it

```yaml
services:
  documenso:
    image: ghcr.io/whallin/documenso:2.23.1-r1
    user: "65532:65532"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    tmpfs:
      - /tmp:uid=65532,gid=65532
    ports: ["127.0.0.1:3000:3000"]
    environment:
      NEXT_PUBLIC_WEBAPP_URL: https://sign.example.com
      NEXT_PRIVATE_DATABASE_URL: postgres://documenso:...@postgres:5432/documenso
      NEXTAUTH_SECRET: ...
      NEXT_PRIVATE_ENCRYPTION_KEY: ...
      NEXT_PRIVATE_ENCRYPTION_SECONDARY_KEY: ...
      NEXT_PRIVATE_SIGNING_LOCAL_FILE_PATH: /opt/documenso/cert.p12
      NEXT_PRIVATE_SIGNING_PASSPHRASE: ...
    volumes:
      - /mnt/user/appdata/documenso/cert.p12:/opt/documenso/cert.p12:ro
```

- Listens on `PORT` (default 3000). Probe `GET /api/health` from outside (200 unless the database or certificate check errors; a missing certificate is a `warning`); no `HEALTHCHECK` is declared. `GET /api/certificate-status` reports whether the p12 opens and is in date.
- The p12 must be readable by 65532.
- Writable paths: `/tmp` (telemetry node id) and `/app/apps/remix/.documenso-license.json` (written only when `NEXT_PRIVATE_DOCUMENSO_LICENSE_KEY` is set; a read-only failure is logged and ignored). Everything else is in PostgreSQL (`NEXT_PUBLIC_UPLOAD_TRANSPORT=database`) or S3.
- Behind a reverse proxy, set `NEXT_PUBLIC_WEBAPP_URL` to the public URL.
- The image has no `/bin/sh`: `docker exec ... sh` does not work. `NEXT_PUBLIC_BASE_PATH` is baked in at build time and is empty here (root path only).

## Security exceptions

None (no `.trivyignore`).

# reactive-resume

Reactive Resume v6 (https://github.com/reactive-resume/reactive-resume, MIT), built from the release tag on `gcr.io/distroless/nodejs26-debian13:nonroot`.
Upstream: `ghcr.io/reactive-resume/reactive-resume:v6.1.3` (`node:26-slim`, starts as root and drops to `node` UID 1000 through `docker-entrypoint.sh`, port 3000, `HEALTHCHECK` with node).

## Upgrading from v5

v6 is a major release: the first v6 start migrates the database (`20261001042749_v6_release`) and drops columns v5 reads, so stop every v5 instance first and back up the database and `/app/data`. See upstream's [Migrating from v5](https://docs.rxresu.me/self-hosting/upgrading-to-v6). `AUTH_SECRET` must now be at least 32 characters in production. Behind a reverse proxy set `TRUSTED_PROXIES`.

## What v6 needs

- PostgreSQL (`DATABASE_URL`), mandatory. Migrations run at every boot from `/app/migrations`.
- `APP_URL` (public URL) and `AUTH_SECRET` (32+ characters), mandatory.
- Storage is the local filesystem under `/app/data` unless `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` and `S3_BUCKET` are set (then S3, e.g. Garage/MinIO/SeaweedFS). Optional.
- Redis (`REDIS_URL`) is optional; `ENCRYPTION_SECRET` only for the AI assistant's stored keys.
- No printer/browserless service: PDFs are rendered in-process (react-pdf), so no Chromium.

## Changed vs upstream

- Same build as upstream's Dockerfile (`vp run --filter web --filter server bundle`, `tooling/docker/precompress.mjs` on the web build, `pnpm --filter server deploy --prod` for the runtime `node_modules`, plus `apps/web/dist-prerender`). pnpm 12.29.0 (upstream's `packageManager`) is installed from a lockfile-pinned npm install (`tools/`) instead of the `ghcr.io/pnpm/pnpm` base.
- Runtime is distroless Node 26 (glibc) instead of `node:26-slim`: no shell, apt, perl or coreutils. Runs as UID/GID 65532 from the start; `/app/data` is owned by it. `docker-entrypoint.sh` (Cloudron secret generation, root-to-node switch) is not shipped.
- `node_modules` loses sourcemaps, typings, markdown and test/docs directories; the web bundle loses `*.map`.
- No dependency overrides: v6.1.3's lockfile already pins fixed versions (better-auth 1.7.30, MCP SDK 1.32.2, body-parser, cross-spawn, undici, ws and others), so the install is frozen as upstream tested it.
- No signal preload: v6 handles SIGTERM/SIGINT itself, so `CMD` is just `apps/server/dist/index.mjs`.
- Left out: `HEALTHCHECK` (probe `GET /api/health` from outside).
- Opt-in `OIDC_ASSUME_EMAIL_VERIFIED=true` (not upstream, default off): adds `trustedProviders: ["custom"]` to better-auth's `account.accountLinking`, so an SSO login from the generic OAuth provider links to the existing account with the same email even when the provider omits `email_verified` (Cloudflare Access SaaS OIDC). Only enable it when the provider restricts who can sign in. The build `sed`-patches the server bundle and fails if upstream's code changes.

## Measured

Not yet measured for v6; see the CI smoke summary on the PR.

The custom smoke test (`test/smoke.sh`) runs under `--read-only --cap-drop ALL` with `/app/data` on a volume: `/api/health` healthy after migrations and reporting v6, `/` and an SPA route, sign-up, sign-in and a rejected wrong password through `/api/auth`, and that `docker stop` ends it promptly.

Not verified: PDF export, resume import, image upload/processing (sharp), S3 storage, SMTP, OAuth providers, the MCP server, the AI assistant, prerendered marketing pages and the v5 to v6 data migration on real data.

## Running it

```yaml
services:
  reactive-resume:
    image: ghcr.io/whallin/reactive-resume:6.1.3-r1
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    user: "65532:65532"
    tmpfs:
      - /tmp
    ports: ["3000:3000"]
    environment:
      APP_URL: https://resume.example.com
      AUTH_SECRET: change-me          # openssl rand -hex 32 (32+ characters)
      DATABASE_URL: postgresql://user:pass@postgres:5432/resume
      # S3_* for object storage instead of /app/data; REDIS_URL optional
    volumes:
      - ./reactive-resume-data:/app/data   # chown -R 65532:65532 ./reactive-resume-data first
```

- Same variables, port and paths as upstream: local storage in `/app/data`, port 3000, `PORT` and `LOCAL_STORAGE_PATH` preset. Upstream runs as `node` (UID/GID 1000), so an existing `/app/data` volume is owned by 1000: `chown -R 65532:65532` it, or keep ownership and set `user: "1000:1000"`. With S3 storage nothing is written there.
- Keep the same `AUTH_SECRET` and database as the current deployment; migrations run automatically on start.

# reactive-resume

Reactive Resume v5 (https://github.com/reactive-resume/reactive-resume, MIT), built from the release tag on `gcr.io/distroless/nodejs24-debian13:nonroot`.
Upstream: `ghcr.io/reactive-resume/reactive-resume:v5.3.2` (`node:24-slim`, runs as `node` UID 1000, port 3000, `HEALTHCHECK` with node). v6 exists upstream; this image stays on v5 (`renovate` is limited to `5.x`) because the deployment tracks `:v5`.

## What v5 needs

- PostgreSQL (`DATABASE_URL`), mandatory. Migrations run at every boot from `/app/migrations`.
- `APP_URL` (public URL) and `AUTH_SECRET`, mandatory.
- Storage is the local filesystem under `/app/data` unless `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` and `S3_BUCKET` are set (then S3, e.g. Garage/MinIO/SeaweedFS). Optional.
- Redis (`REDIS_URL`) and `ENCRYPTION_SECRET` only for the AI agent workspace. Optional.
- No printer/browserless service: PDFs are rendered in-process (react-pdf).

## Changed vs upstream

- Same build as upstream's Dockerfile (`turbo run build` for web and server, `turbo prune server`, production install of the pruned workspace). pnpm 12.4.2 (upstream's `packageManager`) is installed from a lockfile-pinned npm install (`tools/`) instead of the `ghcr.io/pnpm/pnpm` base and `pnpm dlx turbo`.
- Runtime is distroless Node 24 (glibc) instead of `node:24-slim`: no shell, apt, perl or coreutils. Runs as UID/GID 65532; `/app/data` is owned by it.
- `node_modules` loses sourcemaps, typings, markdown and test/docs directories; the web bundle loses `*.map`.
- Dependency fixes. The v5.3.2 lockfile pins versions with fixable HIGH/CRITICAL advisories, which fail this repository's Trivy gate. `overrides.yaml` bumps each to the first fixed release and the pruned install is therefore not frozen: better-auth and its `@better-auth/*` packages 1.7.5 to 1.7.7, `@modelcontextprotocol/sdk` 1.30.0 to 1.32.0 (inside upstream's `^1.30.0`), sharp 0.35.4 to 0.35.6 (`^0.35.4`), body-parser, cross-spawn, undici, ws, engine.io, source-map-js, seroval. This deviates from what upstream tested; the smoke test covers sign-up/sign-in (better-auth) but not the MCP server.
- The lockfile also installs `next`, `vite`, `vitest`, `happy-dom`, `solid-js`, TypeScript and its native compiler through peer dependencies (better-auth's optional peers, devDependencies). The server bundle never imports them; they are removed (upstream ships them).
- Node as PID 1 ignores SIGTERM, so `stop.mjs` is preloaded (`--import`) and exits on SIGTERM/SIGINT.
- Left out: `HEALTHCHECK` (probe `GET /api/health` from outside).

## Measured (CI, amd64 runner, PostgreSQL 18 helper)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 603.2 | 2.91 | 296.0 |
| `ghcr.io/reactive-resume/reactive-resume:v5.3.2` | 992.0 | 2.91 | 291.1 |

Gate: `enforce`, better on size only. Ready time is the same (migrations dominate) and idle memory is about 2% higher, within run-to-run noise. The size is mostly `node_modules` (AI provider SDKs, AWS SDK, react-pdf and fonts), which the server imports.
The custom smoke test (`test/smoke.sh`) runs under `--read-only --cap-drop ALL` with `/app/data` on a volume: `/api/health` healthy after migrations, `/` and an SPA route, sign-up, sign-in and a rejected wrong password through `/api/auth`, and that `docker stop` ends it promptly.

Not verified: PDF export, resume import, image upload/processing (sharp), S3 storage, SMTP, OAuth providers, the MCP server and the AI agent workspace with Redis.

## Running it

```yaml
services:
  reactive-resume:
    image: ghcr.io/whallin/reactive-resume:5.3.2-r1
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    user: "65532:65532"
    tmpfs:
      - /tmp
    ports: ["3000:3000"]
    environment:
      APP_URL: https://resume.example.com
      AUTH_SECRET: change-me          # openssl rand -hex 32
      DATABASE_URL: postgresql://user:pass@postgres:5432/resume
      # S3_* for object storage instead of /app/data; REDIS_URL + ENCRYPTION_SECRET for the agent workspace
    volumes:
      - ./reactive-resume-data:/app/data   # chown -R 65532:65532 ./reactive-resume-data first
```

- Same variables, port and paths as upstream: local storage in `/app/data`, port 3000, `PORT` and `LOCAL_STORAGE_PATH` preset. Upstream runs as `node` (UID/GID 1000), so an existing `/app/data` volume is owned by 1000: `chown -R 65532:65532` it, or keep ownership and set `user: "1000:1000"`. With S3 storage nothing is written there.
- Keep the same `AUTH_SECRET` and database as the current deployment; migrations run automatically on start.

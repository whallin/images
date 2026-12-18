# actual

Actual Budget sync server and web client, from the npm release of `@actual-app/sync-server` (MIT), on `gcr.io/distroless/nodejs24-debian13:nonroot`.

## Changed vs upstream

- Upstream builds the whole yarn monorepo on `node:24-bookworm` and ships it on `node:24-alpine` with tini. Here the published `@actual-app/sync-server` tarball (checksummed, which already depends on the built `@actual-app/web` client) is installed with `npm install --omit=dev`, and only `node_modules` is copied into distroless Node (glibc). No shell, tini, package manager or curl.
- Native addons (`better-sqlite3`, `argon2`, `bcrypt`) use their glibc prebuilds; the build checks they load. Prebuilds for other platforms and musl, the bundled SQLite sources, sourcemaps, typings, markdown and test directories are removed.
- Node as PID 1 ignores SIGTERM, so `stop.mjs` is preloaded (`--import`) and exits on SIGTERM/SIGINT; `docker stop` is immediate. The smoke test checks it.
- Runs as UID/GID 65532; `/data` is owned by it in the image.

Left out: tini (no zombie reaping needed, one process), `HEALTHCHECK` (probe `GET /health` from outside), Alpine/musl.

## Measured (CI, amd64 runner)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 189.9 | 1.11 | 241.5 |
| `ghcr.io/actualbudget/actual:26.12.0-alpine` | 220.1 | 1.37 | 237.0 |

Gate: `enforce`, better on size and ready time. Idle memory is on par (about 2% higher, within run-to-run noise); it is dominated by Node and the loaded server code, not by the base.

## Running it

```yaml
services:
  actual:
    image: ghcr.io/whallin/actual:26.12.0-r1
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["5006:5006"]
    volumes:
      - ./actual-data:/data   # chown -R 65532:65532 ./actual-data first
```

- No `tmpfs` needed: the server writes only under `/data`.
- Upstream (`ghcr.io/actualbudget/actual:*-alpine`) runs as root (its Dockerfile creates uid 1001 `actual` but never sets `USER`), keeps data in `/data` (`server-files/`, `user-files/`, `config.json`), listens on 5006. Same paths here, so an existing `/data` volume migrates by chown to 65532 (files stay root-owned otherwise and are unwritable), or keep ownership and set `user: "0:0"`, or any uid that owns the volume via `user:`.
- Configuration is the same `ACTUAL_*` environment variables as upstream; `ACTUAL_DATA_DIR=/data` is preset. Entrypoint is `node`; the default command is `--import /app/stop.mjs build/app.js` (cwd `/app/node_modules/@actual-app/sync-server`).

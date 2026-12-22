# ghostfolio

[Ghostfolio](https://github.com/ghostfolio/ghostfolio) (NestJS API + Angular client, Prisma) on distroless Node.
Needs PostgreSQL and Redis (Valkey works).

## What is different from upstream

A repack of `ghostfolio/ghostfolio:<version>` (pinned by digest, Renovate bumps tag and digest together): the Nx and
Angular build is not repeated, the application bytes (`/ghostfolio/apps`) are upstream's.

| | upstream | here |
| --- | --- | --- |
| base | `node:22-slim` + apt (`curl`, `openssl`) | `gcr.io/distroless/nodejs22-debian13` (glibc, libssl3) |
| user | `node` (uid 1000) | 65532 |
| entrypoint | `/ghostfolio/entrypoint.sh` (`npx prisma migrate deploy`, `npx prisma db seed`, `exec node main`) | `entrypoint.mjs`: the same three steps without a shell or npx |
| `node_modules` | the whole monorepo's (Angular, Nx, Jest, ts-node, ...) | the closure of what `main.js` requires, plus the Prisma CLI and its seed imports (`prune.mjs`) |
| flagged packages | axios 0.21.4, node-forge 1.4.0, undici 7.30.0, follow-redirects 1.16.0, cross-spawn 7.0.6, underscore 1.13.6, multer 2.4.0, effect 3.20.0, body-parser 2.3.0 | fixed patch/minor releases (checksummed registry tarballs, `patch.mjs`); axios 0.34 needs form-data 4.0.6 and its closure, installed where absent |
| shell, curl, apt | yes | no |
| `HEALTHCHECK` | none in the image (the compose file uses `curl`) | none; check `GET /api/v1/health` from outside |

How the entrypoint differs: migrations run through the Prisma CLI's JS entry (`prisma/build/index.js migrate
deploy`), the seed is `prisma/seed.mts` run by Node's type stripping (the command in `.config/prisma.ts`, run
without the shell Prisma would spawn), then `main.js` is loaded in the same process. `stop.mjs` is preloaded
because Node as PID 1 ignores SIGTERM; it exits on SIGTERM/SIGINT. The build fails if pruning leaves a package
`main.js` requires unloadable (`verify.mjs`) or a patched package misses a dependency (`patch.mjs`).

Left out: arm64, source maps, type declarations, Angular/Nx/Jest tooling, other databases' query compilers in the
Prisma CLI. Not done: packages only required lazily by code `main.js` does not name literally (optional Nest
transports and similar) are pruned; the smoke test covers startup, migrations, seed, health and the client page, not
every feature.

## Measured (CI, amd64)

| | image | size (MiB) | ready (s) | idle memory (MiB) |
| --- | --- | ---: | ---: | ---: |
| ours | `ghostfolio:3.106.0-r1` | 584.5 | 6.05 | 454.6 |
| upstream | `ghostfolio/ghostfolio:3.106.0` | 903.6 | 7.57 | 454.2 |

A second CI run gave 5.37 s vs 7.43 s ready and 411.1 vs 452.5 MiB idle memory. Gate `enforce`: better on size and on
time to ready; idle memory is the same within run-to-run noise (the heap is the NestJS app, not the image).

## Running it

```yaml
services:
  ghostfolio:
    image: ghcr.io/whallin/ghostfolio:3.108.0-r1   # was ghostfolio/ghostfolio:3
    read_only: true
    tmpfs:
      - /tmp:uid=65532,gid=65532
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    init: false                                     # not needed: PID 1 handles SIGTERM (stop.mjs)
    ports: ["3333:3333"]
    environment:                                    # unchanged from the upstream image
      DATABASE_URL: postgresql://user:pass@postgres:5432/ghostfolio-db?connect_timeout=300
      REDIS_HOST: redis
      REDIS_PORT: 6379
      REDIS_PASSWORD: ...
      ACCESS_TOKEN_SALT: ...
      JWT_SECRET_KEY: ...
```

- No volumes: all state is in PostgreSQL and Redis; nothing to chown. Upstream ran as `node` (uid 1000) with
  everything under `/ghostfolio/apps` (api in `/ghostfolio/apps/api`); the paths are the same here.
- Same environment variables; the container runs migrations and the seed on every start, as upstream does.
  It listens on `PORT` (default 3333). Check health with `GET /api/v1/health` from the orchestrator.
- The image has no `/bin/sh`: `docker exec ... sh` and `curl` healthchecks (as in upstream's compose file) do not work.

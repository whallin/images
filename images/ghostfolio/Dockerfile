# syntax=docker/dockerfile:1
# Ghostfolio (NestJS API + Angular client, Prisma, PostgreSQL + Redis) repacked: the app that upstream's
# builder stage produced (/ghostfolio/apps, taken from the official image so the Nx/Angular build is not
# repeated and the bytes are what upstream ships), with the devDependencies pruned (Nx, Angular CLI, Jest,
# ts-node, ... stay out; only the Prisma CLI that `prisma migrate deploy` needs is put back), on distroless
# Node instead of node:22-slim with apt, curl, openssl and a /bin/sh entrypoint.
# Upstream's entrypoint.sh (migrate, seed, `exec node main`) becomes entrypoint.mjs, because Prisma's CLI
# and `npx` need a shell that is not here: migrations run through the Prisma CLI's JS entry, the seed is
# prisma/seed.mts run by Node directly (its own prisma.config.ts command), then the server is loaded in the
# same process. glibc + libssl3 (distroless base) is what the Prisma schema engine needs.
# Port 3333, health: GET /api/v1/health (checked from outside).
ARG BASE=gcr.io/distroless/nodejs22-debian13@sha256:985b7a195968208e02e7af9713e0941b395b71a0cc861f218991076a73a28533

FROM ghostfolio/ghostfolio:3.106.0@sha256:0a1563c364c045fc4fc416a29c2e80c098fc6ab38364e7579f563b6aa680945b AS upstream

# ---- prune: the API's runtime closure of node_modules (see prune.mjs) plus the Prisma CLI, and the
# files a running server never reads ----
FROM upstream AS prune
USER root
WORKDIR /ghostfolio/apps/api
COPY prune.mjs /tmp/prune.mjs
RUN <<'PRUNE'
#!/bin/sh
set -eu
du -sk /ghostfolio/apps/* /ghostfolio/apps/api/node_modules | sed 's/^/before (KiB): /'
node /tmp/prune.mjs prisma @prisma/config @prisma/client @prisma/adapter-pg pg dotenv dotenv-expand
# `prisma migrate deploy` does not use the dev server (@prisma/dev, PGlite), Studio, or the query compilers
# of other databases.
rm -rf node_modules/@electric-sql node_modules/@prisma/dev node_modules/@prisma/studio-core
find node_modules/prisma/build -type f \( -name 'query_compiler_*sqlite*' -o -name 'query_compiler_*mysql*' \
  -o -name 'query_compiler_*sqlserver*' -o -name 'query_compiler_*cockroachdb*' \) -delete
find node_modules -type f \( -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.map' \
  -o -name '*.md' -o -name '*.markdown' \) -delete
rm -f main.js.map
du -sk /ghostfolio/apps/* /ghostfolio/apps/api/node_modules | sed 's/^/after (KiB): /'
du -k -d1 node_modules | sort -rn | head -30
du -k -d2 node_modules/@prisma | sort -rn | head -12
find node_modules/@prisma/engines node_modules/prisma node_modules/.prisma -maxdepth 2 | head -40
find node_modules -name '*.node' -o -name 'schema-engine*' -o -name 'libquery*' | head -20
PRUNE

# ---- final ----
FROM ${BASE}
COPY --from=prune /ghostfolio/apps /ghostfolio/apps
COPY entrypoint.mjs /ghostfolio/entrypoint.mjs
COPY stop.mjs /ghostfolio/stop.mjs
WORKDIR /ghostfolio/apps/api
ENV NODE_ENV=production
EXPOSE 3333
USER 65532:65532
CMD ["--import", "/ghostfolio/stop.mjs", "/ghostfolio/entrypoint.mjs"]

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

# ---- prune: production dependencies plus the Prisma CLI, then what a running server never reads ----
FROM upstream AS prune
USER root
WORKDIR /ghostfolio/apps/api
RUN <<'PRUNE'
#!/bin/sh
set -eu
node -v
du -sk /ghostfolio/apps/* /ghostfolio/apps/api/node_modules | sed 's/^/before (KiB): /'
ls -la /ghostfolio/apps/api /ghostfolio/apps/api/prisma | head -60
cat /ghostfolio/apps/api/.config/prisma.ts
prisma_version=$(node -p "require('./package.json').devDependencies.prisma")
npm prune --omit=dev --no-audit --no-fund
npm install --no-save --no-audit --no-fund --omit=dev "prisma@$prisma_version"
du -sk /ghostfolio/apps/api/node_modules | sed 's/^/after prune (KiB): /'
ls node_modules/.prisma/client | head -30
du -k -d1 node_modules | sort -rn | head -25
find node_modules/@prisma/engines node_modules/prisma -maxdepth 2 | head -40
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

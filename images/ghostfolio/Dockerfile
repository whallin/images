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
# Patch-level releases of packages Trivy flags (HIGH/CRITICAL with a fix) in upstream's lockfile; see patch.mjs.
ADD --checksum=sha256:7a59c195c22306a50936793624330d49379eb3e5cf781bff9c48af348aa9059e https://registry.npmjs.org/axios/-/axios-0.32.0.tgz /fix/axios-0.32.0.tgz
ADD --checksum=sha256:50e0056cf1143c4434fed833fffa99f29fb8379c0467c2c65ad93dc1665375ea https://registry.npmjs.org/node-forge/-/node-forge-1.4.1.tgz /fix/node-forge-1.4.1.tgz
ADD --checksum=sha256:c98bd3881137c11341e8be8d2ec509ebf973b6f8b36d0a4c6d2afcda15e0d712 https://registry.npmjs.org/undici/-/undici-7.30.1.tgz /fix/undici-7.30.1.tgz
ADD --checksum=sha256:97926c99452df68ec21aa3d518101b6d93a803652d6e1e7d70b273a8930224c8 https://registry.npmjs.org/follow-redirects/-/follow-redirects-1.16.2.tgz /fix/follow-redirects-1.16.2.tgz
ADD --checksum=sha256:362828f7bf26b4140738209c146c9ba65aa9e1ffa9005a289ac9e24b26fc7c05 https://registry.npmjs.org/cross-spawn/-/cross-spawn-7.1.1.tgz /fix/cross-spawn-7.1.1.tgz
ADD --checksum=sha256:6547214df2878ae60cc552422ef14af38b8d4e3aa613be5bfe9c52b775d96f7a https://registry.npmjs.org/underscore/-/underscore-1.13.8.tgz /fix/underscore-1.13.8.tgz
ADD --checksum=sha256:b6a535ae5fa87f6cffc90fb213b43c2ea34fdc21dc7ccad3f25caaf009d7fcaa https://registry.npmjs.org/multer/-/multer-2.5.0.tgz /fix/multer-2.5.0.tgz
ADD --checksum=sha256:94d00b7672f53dcb7482c3eea269ae0ce704ff138d07e9103a26433b2bb3d986 https://registry.npmjs.org/effect/-/effect-3.22.1.tgz /fix/effect-3.22.1.tgz
ADD --checksum=sha256:3f6e22dc9710a8bd5942fee8dfbd4632b54980cc2f33854f1ec1e314b17b2357 https://registry.npmjs.org/body-parser/-/body-parser-2.4.0.tgz /fix/body-parser-2.4.0.tgz
COPY prune.mjs patch.mjs /tmp/
RUN <<'PRUNE'
#!/bin/sh
set -eu
du -sk /ghostfolio/apps/* /ghostfolio/apps/api/node_modules | sed 's/^/before (KiB): /'
node /tmp/prune.mjs prisma @prisma/config @prisma/client @prisma/adapter-pg pg dotenv dotenv-expand
node /tmp/patch.mjs
# `prisma migrate deploy` does not use the dev server (@prisma/dev, PGlite), Studio, or the query compilers
# of other databases.
rm -rf node_modules/@electric-sql node_modules/@prisma/dev node_modules/@prisma/studio-core
find node_modules/@prisma/client/runtime -type f \( -name '*.sqlite.*' -o -name '*.mysql.*' -o -name '*.sqlserver.*' \
  -o -name '*.cockroachdb.*' \) -delete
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

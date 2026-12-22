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

FROM ghostfolio/ghostfolio:3.108.0@sha256:00693f77fe5490b73242bf02db8ef12ef8afa13fafe9b72053f0445238afc46e AS upstream

# ---- prune: the API's runtime closure of node_modules (see prune.mjs) plus the Prisma CLI, and the
# files a running server never reads ----
FROM upstream AS prune
USER root
WORKDIR /ghostfolio/apps/api
# Patch-level releases of packages Trivy flags (HIGH/CRITICAL with a fix) in upstream's lockfile; see patch.mjs.
ADD --checksum=sha256:0c0cf3a6d15d7649fa843ab2f5991f5857bc7515d48ae8c35aa5addaf6e5fcdd https://registry.npmjs.org/axios/-/axios-0.34.0.tgz /fix/axios-0.34.0.tgz
ADD --checksum=sha256:50e0056cf1143c4434fed833fffa99f29fb8379c0467c2c65ad93dc1665375ea https://registry.npmjs.org/node-forge/-/node-forge-1.4.1.tgz /fix/node-forge-1.4.1.tgz
ADD --checksum=sha256:c98bd3881137c11341e8be8d2ec509ebf973b6f8b36d0a4c6d2afcda15e0d712 https://registry.npmjs.org/undici/-/undici-7.30.1.tgz /fix/undici-7.30.1.tgz
ADD --checksum=sha256:97926c99452df68ec21aa3d518101b6d93a803652d6e1e7d70b273a8930224c8 https://registry.npmjs.org/follow-redirects/-/follow-redirects-1.16.2.tgz /fix/follow-redirects-1.16.2.tgz
ADD --checksum=sha256:362828f7bf26b4140738209c146c9ba65aa9e1ffa9005a289ac9e24b26fc7c05 https://registry.npmjs.org/cross-spawn/-/cross-spawn-7.1.1.tgz /fix/cross-spawn-7.1.1.tgz
ADD --checksum=sha256:6547214df2878ae60cc552422ef14af38b8d4e3aa613be5bfe9c52b775d96f7a https://registry.npmjs.org/underscore/-/underscore-1.13.8.tgz /fix/underscore-1.13.8.tgz
ADD --checksum=sha256:b6a535ae5fa87f6cffc90fb213b43c2ea34fdc21dc7ccad3f25caaf009d7fcaa https://registry.npmjs.org/multer/-/multer-2.5.0.tgz /fix/multer-2.5.0.tgz
ADD --checksum=sha256:94d00b7672f53dcb7482c3eea269ae0ce704ff138d07e9103a26433b2bb3d986 https://registry.npmjs.org/effect/-/effect-3.22.1.tgz /fix/effect-3.22.1.tgz
ADD --checksum=sha256:3f6e22dc9710a8bd5942fee8dfbd4632b54980cc2f33854f1ec1e314b17b2357 https://registry.npmjs.org/body-parser/-/body-parser-2.4.0.tgz /fix/body-parser-2.4.0.tgz
# Dependencies the axios 0.32 fix adds (form-data and its closure, proxy-from-env); installed only when absent.
ADD --checksum=sha256:fc4d94e9b629f5378367ba46da7d96115696c01e25c99cd57c2c9a3d098bb557 https://registry.npmjs.org/form-data/-/form-data-4.0.6.tgz /new/form-data-4.0.6.tgz
ADD --checksum=sha256:e9d2b03f95573600e1c13124ce618e3142ed2c538d164595bedcd4408b8a4e4c https://registry.npmjs.org/hasown/-/hasown-2.0.4.tgz /new/hasown-2.0.4.tgz
ADD --checksum=sha256:704402651b02a1454f17d445fc7dd716efc282d059407126d58ef30a47e807aa https://registry.npmjs.org/function-bind/-/function-bind-1.1.2.tgz /new/function-bind-1.1.2.tgz
ADD --checksum=sha256:8c254f30f70792645042e4d71f590ec49f8e386a475772f7430c73b964b57dcf https://registry.npmjs.org/asynckit/-/asynckit-0.4.0.tgz /new/asynckit-0.4.0.tgz
ADD --checksum=sha256:49734fc98906e9baaacf8034923470a4c84de72943a7c005face63360701d1c3 https://registry.npmjs.org/mime-types/-/mime-types-2.1.35.tgz /new/mime-types-2.1.35.tgz
ADD --checksum=sha256:b8e70bb4d52acd5d0d1ed848c0e6e3c903a533aa500acffbe003f011b18f9e3b https://registry.npmjs.org/mime-db/-/mime-db-1.52.0.tgz /new/mime-db-1.52.0.tgz
ADD --checksum=sha256:b6be5aabe53e90635beb77cd0e0ba7ae6a25c8cf903b15fcc342353e732e1512 https://registry.npmjs.org/combined-stream/-/combined-stream-1.0.8.tgz /new/combined-stream-1.0.8.tgz
ADD --checksum=sha256:ac38fce4217dfb1d772427c7d8d0d073e35ecd832915e97a61d9ab5c504129d3 https://registry.npmjs.org/delayed-stream/-/delayed-stream-1.0.0.tgz /new/delayed-stream-1.0.0.tgz
ADD --checksum=sha256:5675f51a5c33ee402bff8a2a341a0390f85e82d3c199859244d2f67091b0b93d https://registry.npmjs.org/es-set-tostringtag/-/es-set-tostringtag-2.1.0.tgz /new/es-set-tostringtag-2.1.0.tgz
ADD --checksum=sha256:d14dd1c35b4bd3b8aca3219fd3627eb7f3eb49cf6b4c8a7ca58b91fd7a190993 https://registry.npmjs.org/es-errors/-/es-errors-1.3.0.tgz /new/es-errors-1.3.0.tgz
ADD --checksum=sha256:d39386313a24e73214aad6709450d292551f6763ff3c512db7f8aedf6c2755af https://registry.npmjs.org/get-intrinsic/-/get-intrinsic-1.3.1.tgz /new/get-intrinsic-1.3.1.tgz
ADD --checksum=sha256:d536d0de4dd285dc1468fbb7f39334a47ee0eec9c27f9b626a6e71466c9fda82 https://registry.npmjs.org/gopd/-/gopd-1.2.0.tgz /new/gopd-1.2.0.tgz
ADD --checksum=sha256:eb2cc52afb1f1fd82c5fc2a58c2380f0f16fdcdb5631538f3c66887435d70681 https://registry.npmjs.org/get-proto/-/get-proto-1.0.1.tgz /new/get-proto-1.0.1.tgz
ADD --checksum=sha256:ed1342228c82c10df9921c59d684df516a0cd6ed25b61e5f9d6330895326cfdb https://registry.npmjs.org/dunder-proto/-/dunder-proto-1.0.1.tgz /new/dunder-proto-1.0.1.tgz
ADD --checksum=sha256:073e9ff9dbabedf5c128020a677381e9f92c90188d118830b30a7656a7c37d2c https://registry.npmjs.org/call-bind-apply-helpers/-/call-bind-apply-helpers-1.0.2.tgz /new/call-bind-apply-helpers-1.0.2.tgz
ADD --checksum=sha256:f295c5df6751c65b4b9492b03c88fab5e13419de28a51ecdf17e693b4a421af0 https://registry.npmjs.org/es-object-atoms/-/es-object-atoms-1.1.2.tgz /new/es-object-atoms-1.1.2.tgz
ADD --checksum=sha256:4460c7532f28b8df2ddc9a1ec17816d43c24d4b9591dc6c5936b82f7f86ae7c5 https://registry.npmjs.org/has-symbols/-/has-symbols-1.1.0.tgz /new/has-symbols-1.1.0.tgz
ADD --checksum=sha256:c196bf959c5478704aa39c11d2d87ce5e05d9cc6d20c3f04fccef74102cc6fdc https://registry.npmjs.org/async-function/-/async-function-1.0.0.tgz /new/async-function-1.0.0.tgz
ADD --checksum=sha256:b8c2c35575493dc086df88cfc468a9e2651b6617336480ab3f00fcf853f443a7 https://registry.npmjs.org/math-intrinsics/-/math-intrinsics-1.1.0.tgz /new/math-intrinsics-1.1.0.tgz
ADD --checksum=sha256:5986b8b13121340a8b0d5c7d8f0f961aa80ef3a74515ca9cb7a78d86ed0385f7 https://registry.npmjs.org/es-define-property/-/es-define-property-1.0.1.tgz /new/es-define-property-1.0.1.tgz
ADD --checksum=sha256:817d539f17b5c53295c82f50380c4c79608a15d70f753d26496cdf1a194acb66 https://registry.npmjs.org/generator-function/-/generator-function-2.0.1.tgz /new/generator-function-2.0.1.tgz
ADD --checksum=sha256:bd973652f0df84d3d956b8c18a6ad3a88c2796b4e35aa86d0814ce88cf593a45 https://registry.npmjs.org/async-generator-function/-/async-generator-function-1.0.0.tgz /new/async-generator-function-1.0.0.tgz
ADD --checksum=sha256:dc1c74e3f1179a6271f84747d72c89f258aa46ad3e6464fae0e41737a7f0ef7b https://registry.npmjs.org/has-tostringtag/-/has-tostringtag-1.0.2.tgz /new/has-tostringtag-1.0.2.tgz
ADD --checksum=sha256:94082454f05d3cac93e9709306c2bff175da0cb890ceba470fa80c906a17de0f https://registry.npmjs.org/proxy-from-env/-/proxy-from-env-1.1.0.tgz /new/proxy-from-env-1.1.0.tgz
COPY prune.mjs patch.mjs verify.mjs /tmp/
RUN <<'PRUNE'
#!/bin/sh
set -eu
du -sk /ghostfolio/apps/* /ghostfolio/apps/api/node_modules | sed 's/^/before (KiB): /'
node /tmp/prune.mjs prisma @prisma/config @prisma/client @prisma/adapter-pg pg dotenv dotenv-expand
node /tmp/patch.mjs
node /tmp/verify.mjs
# Tarball members can be mode 0600; the server runs as another uid.
chmod -R u=rwX,go=rX /ghostfolio/apps
# The Prisma CLI requires @prisma/studio-core/data/* and @prisma/dev/internal/state at load time (every command,
# `migrate deploy` included), so those two packages stay; what they and the CLI never load for a migration goes:
# studio's React UI (dist/ui, only for `prisma studio`) with its elkjs, PGlite (@prisma/dev's database for
# `prisma dev`), effect's TypeScript sources (effect/dist is what runs) and upstream's Storybook build.
# Query compilers of other databases are never loaded.
rm -rf node_modules/@prisma/studio-core/dist/ui node_modules/elkjs node_modules/@electric-sql node_modules/effect/src \
  /ghostfolio/apps/client/development/storybook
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
# The modules the CLI requires at load time must still resolve, or the build fails.
node -e 'for (const m of ["@prisma/studio-core/data/bff", "@prisma/studio-core/data/mysql2", "@prisma/studio-core/data/node-sqlite", "@prisma/studio-core/data/postgresjs", "@prisma/dev/internal/state"]) require(m)'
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

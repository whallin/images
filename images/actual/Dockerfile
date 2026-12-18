# syntax=docker/dockerfile:1
# Actual Budget sync server (MIT) from the npm release of @actual-app/sync-server, which bundles the
# built web client (@actual-app/web) as a dependency, on distroless Node. Upstream ships the same
# server on node:24-alpine and builds the whole yarn monorepo; here only the production dependency
# closure is installed, with the prebuilt addons of other platforms and the SQLite sources dropped. The native addons (better-sqlite3, argon2, bcrypt) are glibc builds, which is
# what distroless nodejs is; no shell, tini or package manager in the final stage.
#   node build/app.js    (cwd the package dir)   runs migrations, then serves on :5006; data in /data
# Node as PID 1 ignores SIGTERM without a handler, so stop.mjs (preloaded) exits on SIGTERM/SIGINT.
# Health: GET /health (checked from outside).
ARG NODE=node:24.22.1-bookworm@sha256:d862bb5d082c5ae0210ac07e8c0344cb8cf7bef6d78e9b8c50c179da923108ea
ARG BASE=gcr.io/distroless/nodejs24-debian13:nonroot@sha256:5fdb66b60fd1637afb585b529db7d4a3c58df77d6deecae93e6fb918844497fe
ARG VERSION
ARG SRC_SHA256=427df674c55538d89cace8f00cfe69b3ba051fbbebbebb4d9f707304f23fa612

# ---- build: production install of the release tarball (the full Debian node image has the
# toolchain if a native addon has no prebuilt binary), then cut what a running server never reads ----
FROM ${NODE} AS build
ARG VERSION
ARG SRC_SHA256
ADD --checksum=sha256:${SRC_SHA256} https://registry.npmjs.org/@actual-app/sync-server/-/sync-server-${VERSION}.tgz /src.tgz
WORKDIR /app
RUN --mount=type=cache,target=/root/.npm \
    npm install --omit=dev --no-audit --no-fund --loglevel=error /src.tgz \
 && find node_modules -type d \( -name test -o -name tests -o -name docs -o -name .github \) -prune -exec rm -rf {} + \
 && find node_modules -type f \( -name '*.map' -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.md' -o -name '*.markdown' \) -delete \
 && rm -rf node_modules/better-sqlite3/deps node_modules/better-sqlite3/src node_modules/better-sqlite3/binding.gyp \
 && find node_modules/better-sqlite3/prebuilds -type f ! -name linux-x64.node -delete \
 && find node_modules/argon2/prebuilds node_modules/bcrypt/prebuilds -mindepth 1 -maxdepth 1 ! -name linux-x64 -exec rm -rf {} + \
 && find node_modules/argon2/prebuilds node_modules/bcrypt/prebuilds -name '*.musl.node' -delete \
 && node -e "import('better-sqlite3').then(m=>new m.default(':memory:')).then(()=>import('argon2')).then(()=>import('bcrypt')).then(()=>console.log('native addons load'))"
RUN mkdir /data

# ---- final ----
FROM ${BASE}
COPY --from=build /app/node_modules /app/node_modules
COPY --from=build --chown=65532:65532 /data /data
COPY stop.mjs /app/stop.mjs
WORKDIR /app/node_modules/@actual-app/sync-server
ENV NODE_ENV=production ACTUAL_DATA_DIR=/data
EXPOSE 5006
VOLUME /data
USER 65532:65532
CMD ["--import", "/app/stop.mjs", "build/app.js"]

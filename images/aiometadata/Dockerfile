# syntax=docker/dockerfile:1
# AIOMetadata (Stremio metadata addon; AGPL-3.0-or-later with FSL-1.1-ALv2 parts) built from the release tag
# on distroless Node. Upstream builds on node:24-alpine and ships a full second `npm ci` on the same Alpine
# runtime with wget and an entrypoint.sh; here the same two builds (vite client, tsc server) run on Debian,
# the production dependency closure is installed once, pruned of what a running server never reads, and
# copied into distroless nodejs24 (glibc, no shell, npm, wget or apk).
#   node dist/server/server.js   (cwd /app)   serves :3232, needs Redis 8+/Valkey 9+ (HSETEX), data in addon/data
# Left out: client-only packages (react-dom, recharts, lucide-react, react-icons, framer-motion, world-atlas;
# the vite bundle already contains them, and tsc drops simklUtils' unused framer-motion import), the addon/
# TypeScript sources (dist/server is compiled from them; only addon/data is read at run
# time), npm/corepack, wget, upstream's HEALTHCHECK (probe GET /health/live or /health/ready from outside).
ARG NODE=node:24.22.1-bookworm@sha256:d862bb5d082c5ae0210ac07e8c0344cb8cf7bef6d78e9b8c50c179da923108ea
ARG BASE=gcr.io/distroless/nodejs24-debian13:nonroot@sha256:5fdb66b60fd1637afb585b529db7d4a3c58df77d6deecae93e6fb918844497fe

FROM scratch AS src
ARG VERSION
ADD https://github.com/cedya77/aiometadata.git#v${VERSION} /

# ---- build: client (vite) and server (tsc) with the dev dependencies, as upstream ----
FROM ${NODE} AS build
WORKDIR /app
COPY --from=src /package.json /package-lock.json ./
RUN --mount=type=cache,target=/root/.npm \
    npm ci --no-audit --no-fund --loglevel=error
COPY --from=src / ./
RUN npm run build && npm run build:backend

# ---- deps: production install, then cut what a running server never reads ----
FROM ${NODE} AS deps
ARG SOURCE_DATE_EPOCH=0
WORKDIR /app
COPY --from=src /package.json /package-lock.json ./
RUN --mount=type=cache,target=/root/.npm \
    npm ci --omit=dev --no-audit --no-fund --loglevel=error \
 && find node_modules -type d \( -name test -o -name tests -o -name docs -o -name .github \) -prune -exec rm -rf {} + \
 && find node_modules -type f \( -name '*.map' -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.md' -o -name '*.markdown' \) -delete \
 && rm -rf node_modules/react-icons node_modules/world-atlas node_modules/react-dom node_modules/recharts node_modules/lucide-react node_modules/framer-motion \
 && rm -rf node_modules/better-sqlite3/deps node_modules/better-sqlite3/src node_modules/better-sqlite3/binding.gyp \
 && find node_modules/bcrypt/prebuilds -mindepth 1 -maxdepth 1 ! -name linux-x64 -exec rm -rf {} + \
 && find node_modules/bcrypt/prebuilds -name '*musl*' -delete \
 && node -e "require('better-sqlite3');require('bcrypt');require('sharp');require('lz4-napi');console.log('native addons load')"

# ---- stage: the runtime tree, timestamps fixed, addon/data owned by the runtime user ----
FROM ${NODE} AS stage
ARG SOURCE_DATE_EPOCH=0
COPY --from=deps /app/node_modules /out/app/node_modules
COPY --from=build /app/package.json /app/LICENSE /app/LICENSE-FSL.md /app/LICENSING.md /app/NOTICE /app/TRADEMARKS.md /app/THIRD_PARTY_NOTICES.txt /out/app/
COPY --from=build /app/LICENSES /out/app/LICENSES
COPY --from=build /app/dist /out/app/dist
COPY --from=build /app/public /out/app/public
RUN ! grep -rEq "require\(['\"](react-icons|world-atlas|react-dom|recharts|lucide-react|framer-motion)[/'\"]" /out/app/dist/server \
 && mkdir -p /out/addon/data \
 && find /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

# ---- final ----
FROM ${BASE}
COPY --from=stage /out/app /app
COPY --from=stage --chown=65532:65532 /out/addon /app/addon
WORKDIR /app
ENV UV_THREADPOOL_SIZE=16 DOTENV_CONFIG_QUIET=true NODE_ENV=production MALLOC_ARENA_MAX=2
EXPOSE 3232
VOLUME /app/addon/data
USER 65532:65532
CMD ["dist/server/server.js"]

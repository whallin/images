# syntax=docker/dockerfile:1
# Reactive Resume v5 (MIT): the Hono server (tsdown bundle, ESM) serving the Vite web build, on distroless
# Node. Same build as upstream's Dockerfile (turbo build of web and server, then a production-only install
# of the pruned server workspace) with these differences: pnpm comes from a lockfile-pinned npm install
# instead of the ghcr.io/pnpm/pnpm base and `pnpm dlx turbo`; the runtime is gcr.io/distroless/nodejs24
# instead of node:24-slim (no shell, apt, perl or coreutils, no HEALTHCHECK); node_modules loses
# typings, sourcemaps, markdown and test dirs; the web bundle loses *.map.
#   node apps/server/dist/index.mjs   (cwd /app)   runs migrations from /app/migrations, serves :3000
# Needs PostgreSQL (DATABASE_URL), APP_URL and AUTH_SECRET. Storage is local (/app/data) unless S3_* is set;
# Redis (REDIS_URL, agent workspace) is optional. PDFs are rendered in-process (react-pdf), no printer service.
# Node as PID 1 ignores SIGTERM without a handler, so stop.mjs (preloaded) exits on SIGTERM/SIGINT.
ARG NODE=node:24.22.1-bookworm@sha256:d862bb5d082c5ae0210ac07e8c0344cb8cf7bef6d78e9b8c50c179da923108ea
ARG BASE=gcr.io/distroless/nodejs24-debian13:nonroot@sha256:5fdb66b60fd1637afb585b529db7d4a3c58df77d6deecae93e6fb918844497fe

FROM scratch AS src
ARG VERSION
ADD https://github.com/reactive-resume/reactive-resume.git#v${VERSION} /

# ---- build: pnpm (pinned by lockfile hash), full install, turbo build of web and server ----
FROM ${NODE} AS build
ENV CI=1 TURBO_TELEMETRY_DISABLED=1 LEFTHOOK=0 PATH=/tools/node_modules/.bin:$PATH
COPY tools/package.json tools/package-lock.json /tools/
RUN --mount=type=cache,target=/root/.npm npm ci --prefix /tools --no-audit --no-fund && pnpm --version
WORKDIR /app
COPY --from=src / ./
RUN --mount=type=cache,id=pnpm-store,target=/pnpm/store \
    pnpm install --frozen-lockfile --store-dir=/pnpm/store
RUN rm -rf apps/web/dist apps/server/dist \
 && NODE_OPTIONS=--max-old-space-size=4096 pnpm turbo run build --filter=web --filter=server --force \
 && find apps/web/dist -name '*.map' -delete \
 && pnpm turbo prune server --docker --out-dir /prune

# ---- deps: production install of the pruned server workspace, then cut what a running server never reads ----
FROM ${NODE} AS deps
ENV CI=1 PATH=/tools/node_modules/.bin:$PATH
COPY tools/package.json tools/package-lock.json /tools/
RUN --mount=type=cache,target=/root/.npm npm ci --prefix /tools --no-audit --no-fund && pnpm --version
WORKDIR /app
COPY --from=build /prune/json/ ./
COPY --from=build /prune/pnpm-lock.yaml ./pnpm-lock.yaml
COPY overrides.yaml /overrides.yaml
# v5.3.2's lockfile pins versions with fixable HIGH/CRITICAL advisories (better-auth 1.7.5, the MCP SDK
# 1.30.0, body-parser, cross-spawn, undici, ws, engine.io, sharp and others). overrides.yaml bumps each to the
# first fixed release (same minor or inside the declared range); the install is then not frozen. The
# development-only packages the lockfile pulls in as peers (next, vite, vitest, happy-dom, solid-js,
# TypeScript and its native compiler) are never imported by the server bundle and are removed.
RUN --mount=type=cache,id=pnpm-store,target=/pnpm/store \
    sed -i '/^overrides:/r /overrides.yaml' pnpm-workspace.yaml \
 && grep -q "better-auth: 1.7.7" pnpm-workspace.yaml \
 && pnpm install --prod --no-frozen-lockfile --store-dir=/pnpm/store \
 && cd node_modules/.pnpm \
 && find . -maxdepth 1 \( -name 'next@*' -o -name 'vite@*' -o -name 'vitest@*' -o -name '@vitest+*' -o -name 'happy-dom@*' \
      -o -name 'solid-js@*' -o -name 'typescript@*' -o -name '@typescript+*' \) -exec rm -rf {} + \
 && cd /app \
 && find node_modules apps/server/node_modules -type d \( -name test -o -name tests -o -name docs -o -name .github \) -prune -exec rm -rf {} + \
 && find node_modules apps/server/node_modules -type f \( -name '*.map' -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.md' -o -name '*.markdown' \) -delete

# ---- stage: the runtime tree, timestamps fixed, /app/data owned by the runtime user ----
FROM ${NODE} AS stage
ARG SOURCE_DATE_EPOCH=0
WORKDIR /out/app
COPY --from=deps /app/node_modules ./node_modules
COPY --from=deps /app/package.json /app/pnpm-lock.yaml /app/pnpm-workspace.yaml ./
COPY --from=deps /app/apps/server/package.json ./apps/server/package.json
COPY --from=deps /app/apps/server/node_modules ./apps/server/node_modules
COPY --from=build /app/apps/web/dist ./apps/web/dist
COPY --from=build /app/apps/server/dist ./apps/server/dist
COPY --from=build /app/migrations ./migrations
COPY stop.mjs ./stop.mjs
RUN mkdir /out/data && find /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

# ---- final ----
FROM ${BASE}
COPY --from=stage /out/app /app
COPY --from=stage --chown=65532:65532 /out/data /app/data
WORKDIR /app
ENV NODE_ENV=production PORT=3000 LOCAL_STORAGE_PATH=/app/data
EXPOSE 3000
VOLUME /app/data
USER 65532:65532
CMD ["--import", "/app/stop.mjs", "apps/server/dist/index.mjs"]

# syntax=docker/dockerfile:1
# Documenso (document signing; AGPL-3.0, packages/ee under the Documenso Commercial License) built from the release
# tag on distroless Node. Same build as upstream's docker/Dockerfile (turbo prune, npm ci, `turbo run build
# --filter=@documenso/remix...`, then `npm ci --omit=dev` and `prisma generate --generator client` for the runtime
# tree) with these differences: it runs on Debian (glibc) instead of node:24-alpine, so the glibc prebuilds of
# sharp, skia-canvas, @napi-rs/canvas, @node-rs/bcrypt and the Prisma engines are used; the runtime is
# gcr.io/distroless/nodejs24-debian13 (no shell, npm, npx, apk); docker/start.sh becomes entrypoint.mjs
# (migrate, then the server in the same process); node_modules loses sourcemaps, typings, markdown and test/docs
# dirs; the build has no PostHog telemetry key baked in (upstream's image does).
#   node entrypoint.mjs   (cwd /app/apps/remix)   `prisma migrate deploy`, then build/server/main.js on :3000
# Needs PostgreSQL (NEXT_PRIVATE_DATABASE_URL), NEXTAUTH_SECRET, NEXT_PRIVATE_ENCRYPTION_KEY and _SECONDARY_KEY,
# NEXT_PUBLIC_WEBAPP_URL, and a PKCS#12 file at NEXT_PRIVATE_SIGNING_LOCAL_FILE_PATH to seal documents.
# Left out: the docs and openpage-api apps, Chromium (PDFs are rendered in-process; docker/Dockerfile.chromium
# is a separate upstream image), upstream's start.sh banner. Health: GET /api/health (checked from outside).
ARG NODE=node:24.22.1-bookworm@sha256:d862bb5d082c5ae0210ac07e8c0344cb8cf7bef6d78e9b8c50c179da923108ea
ARG BASE=gcr.io/distroless/nodejs24-debian13:nonroot@sha256:5fdb66b60fd1637afb585b529db7d4a3c58df77d6deecae93e6fb918844497fe

FROM scratch AS src
ARG VERSION
ADD https://github.com/documenso/documenso.git#v${VERSION} /

# ---- prune: only the workspaces @documenso/remix needs (prune must run before any npm ci) ----
FROM ${NODE} AS prune
ENV TURBO_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1
WORKDIR /app
COPY --from=src / ./
RUN --mount=type=cache,target=/root/.npm \
    npm install -g "turbo@$(node -p "require('./package-lock.json').packages['node_modules/turbo'].version")" \
 && turbo prune --scope=@documenso/remix --docker

# ---- build: all dependencies, then the Vite/React Router app and the Hono server ----
FROM ${NODE} AS build
# The encryption keys are placeholders needed only while the app is built; they are not in the final image.
ENV HUSKY=0 DOCKER_OUTPUT=1 TURBO_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1 NEXT_TELEMETRY_DISABLED=1 \
    NEXT_PRIVATE_ENCRYPTION_KEY=CAFEBABE NEXT_PRIVATE_ENCRYPTION_SECONDARY_KEY=DEADBEEF
WORKDIR /app
COPY --from=src /.gitignore ./.gitignore
COPY --from=prune /app/out/json/ ./
COPY --from=prune /app/out/package-lock.json ./package-lock.json
COPY --from=src /lingui.config.ts ./lingui.config.ts
COPY --from=src /patches ./patches
RUN --mount=type=cache,target=/root/.npm \
    npm ci --no-audit --no-fund --loglevel=error
COPY --from=prune /app/out/full/ ./
COPY --from=src /turbo.json ./turbo.json
# Cloudflare Access one-time PIN and passkey logins send no `name` claim, and upstream rejects OIDC sign-in
# without one. Fall back to the email's local part; the user can rename themselves in settings.
RUN f=packages/auth/server/lib/utils/handle-oauth-callback-url.ts \
 && grep -q 'const name = claims.name;' "$f" \
 && sed -i "s/const name = claims.name;/const name = typeof claims.name === 'string' \&\& claims.name.trim() ? claims.name : typeof claims.email === 'string' ? claims.email.split('@')[0] : undefined;/" "$f" \
 && grep -q "claims.email.split('@')\[0\]" "$f"
RUN NODE_OPTIONS=--max-old-space-size=8192 npx turbo run build --filter=@documenso/remix... \
 && find apps/remix/build -name '*.map' -delete

# ---- deps: production-only runtime tree (as upstream's runner stage), then cut what a running server never reads ----
FROM ${NODE} AS deps
# Target is an Intel i5-12400. No addon is compiled today (sharp, skia-canvas, @napi-rs/canvas, @node-rs/bcrypt and the
# Prisma engines are prebuilt and stay as shipped); these apply if an install ever falls back to node-gyp.
ENV HUSKY=0 DOCKER_OUTPUT=1 CHECKPOINT_DISABLE=1 CFLAGS="-O2 -march=x86-64-v3 -mtune=alderlake" CXXFLAGS="-O2 -march=x86-64-v3 -mtune=alderlake"
WORKDIR /app
COPY --from=prune /app/out/json/ ./
COPY --from=prune /app/out/package-lock.json ./package-lock.json
COPY --from=prune /app/out/full/packages/tailwind-config ./packages/tailwind-config
COPY --from=src /patches ./patches
RUN --mount=type=cache,target=/root/.npm \
    npm ci --omit=dev --no-audit --no-fund --loglevel=error
COPY --from=build /app/packages/prisma/schema.prisma ./packages/prisma/schema.prisma
COPY --from=build /app/packages/prisma/migrations ./packages/prisma/migrations
COPY --from=build /app/apps/remix/build ./apps/remix/build
COPY --from=build /app/apps/remix/public ./apps/remix/public
# The license check writes its cache file beside the app, on the read-only root: point it at the /tmp tmpfs.
RUN ln -s /tmp/.documenso-license.json apps/remix/.documenso-license.json
# Only the client generator: the schema's other generators (kysely, zod, json types) are dev dependencies.
RUN --mount=type=cache,target=/root/.npm \
    node_modules/.bin/prisma generate --schema ./packages/prisma/schema.prisma --generator client \
 && rm -rf node_modules/react-email/dist/cli node_modules/esbuild node_modules/@esbuild node_modules/.bin/esbuild \
      node_modules/.bin/email \
 && find node_modules -type d \( -name test -o -name tests -o -name docs -o -name .github \) -prune -exec rm -rf {} + \
 && find node_modules -type f \( -name '*.map' -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.md' -o -name '*.markdown' \) -delete \
 && du -k -d1 node_modules | sort -rn | head -25 \
 && du -sk apps/remix/build apps/remix/public \
 && find node_modules -name '*.node' -exec ldd {} + | awk '/=>/ { print $1 }' | sort -u

# ---- stage: the runtime tree, timestamps fixed ----
FROM ${NODE} AS stage
ARG SOURCE_DATE_EPOCH=0
COPY --from=deps /app /out/app
RUN find /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

# ---- final ----
FROM ${BASE}
COPY --from=stage /out/app /app
COPY entrypoint.mjs /app/entrypoint.mjs
COPY stop.mjs /app/stop.mjs
WORKDIR /app/apps/remix
ENV NODE_ENV=production PORT=3000 CHECKPOINT_DISABLE=1
EXPOSE 3000
USER 65532:65532
CMD ["--import", "/app/stop.mjs", "/app/entrypoint.mjs"]

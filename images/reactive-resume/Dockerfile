# syntax=docker/dockerfile:1
# Reactive Resume v6 (MIT): the Hono server (tsdown bundle, ESM) serving the Vite web build and its prerendered
# marketing pages, on distroless Node. Same build as upstream's Dockerfile (`vp run bundle` for web and server,
# brotli precompression of the web build, `pnpm --filter server deploy --prod` for the runtime node_modules) with
# these differences: pnpm comes from a lockfile-pinned npm install instead of the ghcr.io/pnpm/pnpm base; the
# runtime is gcr.io/distroless/nodejs26 instead of node:26-slim (no shell, apt, perl or coreutils, no
# HEALTHCHECK, no docker-entrypoint.sh: it only serves Cloudron and the root-to-node switch); node_modules loses
# typings, sourcemaps, markdown and test dirs and the mobile/CLI tooling its peers pull in; the web bundle loses *.map.
#   node apps/server/dist/index.mjs   (cwd /app)   runs migrations from /app/migrations, serves :3000
# Needs PostgreSQL (DATABASE_URL), APP_URL and AUTH_SECRET (32+ characters). Storage is local (/app/data) unless
# S3_* is set; Redis (REDIS_URL) is optional. PDFs are rendered in-process (react-pdf), no printer service.
# v6 handles SIGTERM/SIGINT itself (apps/server/src/index.ts), so no signal preload is needed as PID 1.
ARG NODE=node:26.15.1-bookworm@sha256:46b1474ea201f33d5e7e48161021d9951de265d886ec0e638ebfb430ac3e84be
ARG BASE=gcr.io/distroless/nodejs26-debian13:nonroot@sha256:1999add58ac3e8267655ac284abb7a518edd4bc39c2d41fa77beb50844421661

FROM scratch AS src
ARG VERSION
ADD https://github.com/reactive-resume/reactive-resume.git#v${VERSION} /

# ---- build: pnpm (pinned by lockfile hash), install, bundle web and server, precompress the web build ----
FROM ${NODE} AS build
ENV CI=1 VP_GIT_HOOKS=0 PATH=/tools/node_modules/.bin:$PATH
COPY tools/package.json tools/package-lock.json /tools/
RUN --mount=type=cache,target=/root/.npm npm ci --prefix /tools --no-audit --no-fund && pnpm --version
WORKDIR /app
COPY --from=src / ./
RUN --mount=type=cache,id=pnpm-store,target=/pnpm/store \
    pnpm --filter reactive-resume --filter 'web...' --filter 'server...' --filter '@reactive-resume/tooling...' \
    install --frozen-lockfile --store-dir=/pnpm/store
RUN NODE_OPTIONS=--max-old-space-size=4096 pnpm exec vp run --filter web --filter server bundle \
 && find apps/web/dist apps/web/dist-prerender -name '*.map' -delete \
 && node tooling/docker/precompress.mjs apps/web/dist

# ---- deps: production-only runtime tree of the server workspace, then cut what a running server never reads ----
FROM build AS deps
RUN --mount=type=cache,id=pnpm-store,target=/pnpm/store \
    pnpm --filter server deploy --prod --store-dir=/pnpm/store /prod/server \
 && find /prod/server/node_modules -type d \( -name test -o -name tests -o -name docs -o -name .github \) -prune -exec rm -rf {} + \
 && find /prod/server/node_modules -type f \( -name '*.map' -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.md' -o -name '*.markdown' \) -delete
# drizzle-orm's optional expo-sqlite peer is auto-installed, which drags in expo, react-native, metro and hermes (the
# mobile app's toolchain), and drizzle-kit, esbuild and lightningcss are CLI/build tools: the server bundle imports
# none of them (esbuild is only in react-email's CLI). Match the pnpm store dirs by name prefix, not substring:
# drizzle-orm's own store dir carries "expo-sqlite" in its peer suffix. Then drop the links left dangling.
RUN find /prod/server/node_modules/.pnpm /prod/server/node_modules -maxdepth 1 \( \
      -name 'expo@*' -o -name 'expo-*' -o -name '@expo' -o -name '@expo+*' \
      -o -name 'react-native@*' -o -name 'react-native-*' -o -name '@react-native' -o -name '@react-native+*' \
      -o -name 'babel-preset-expo@*' -o -name 'hermes-compiler@*' -o -name 'metro@*' -o -name 'metro-*' \
      -o -name 'esbuild@*' -o -name '@esbuild' -o -name '@esbuild+*' -o -name 'lightningcss@*' -o -name 'lightningcss-*' \
      -o -name 'drizzle-kit@*' -o -name 'fb-dotslash@*' \
    \) -prune -exec rm -rf {} + \
 && find /prod/server/node_modules -xtype l -delete

# ---- stage: the runtime tree, timestamps fixed, /app/data owned by the runtime user ----
FROM ${NODE} AS stage
ARG SOURCE_DATE_EPOCH=0
WORKDIR /out/app
COPY --from=deps /app/package.json /app/pnpm-lock.yaml /app/pnpm-workspace.yaml ./
COPY --from=deps /prod/server/package.json ./apps/server/package.json
COPY --from=deps /prod/server/node_modules ./apps/server/node_modules
COPY --from=build /app/apps/web/dist ./apps/web/dist
COPY --from=build /app/apps/web/dist-prerender ./apps/web/dist-prerender
COPY --from=build /app/apps/server/dist ./apps/server/dist
COPY --from=build /app/migrations ./migrations
# Opt-in OIDC_ASSUME_EMAIL_VERIFIED=true (not upstream): trust the generic OAuth provider ("custom") for account
# linking, since better-auth otherwise links an SSO login to an existing email-matched account only when the
# provider reports email_verified=true (Cloudflare Access SaaS OIDC omits it). Patches `account.accountLinking`
# in the server bundle (packages/auth/src/config.ts); fails the build if upstream's code no longer matches.
# Unset or any other value: behaviour is upstream's.
RUN <<'TRUST'
#!/bin/sh
set -eu
f=$(grep -l 'accountLinking: { enabled: true },' /out/app/apps/server/dist/*.mjs)
[ "$(echo "$f" | wc -l)" = 1 ]
sed -i 's/accountLinking: { enabled: true },/accountLinking: { enabled: true, trustedProviders: process.env.OIDC_ASSUME_EMAIL_VERIFIED === "true" ? ["custom"] : [] },/' "$f"
[ "$(grep -c 'OIDC_ASSUME_EMAIL_VERIFIED' "$f")" = 1 ]
TRUST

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
CMD ["apps/server/dist/index.mjs"]

# syntax=docker/dockerfile:1
# Ontime from the tagged source release, built like upstream (`pnpm build:docker`: the server bundled by
# esbuild into one CommonJS file, the client built by Vite) but on a checksummed source archive and distroless
# Node instead of node:alpine as root. Runs as 65532 with data in /data (ONTIME_DATA). See README.md.
#   node server/docker.cjs   (cwd /app, port 4001; OSC in 8888/udp, OSC out 9999/udp)
ARG NODE=node:24.22.1-trixie-slim@sha256:89c5244bc22a9bc3287d89ebc7e49b9cb5bb84cd40e6175ac3421d5a9f68b95a
ARG BASE=gcr.io/distroless/nodejs24-debian13:nonroot@sha256:5fdb66b60fd1637afb585b529db7d4a3c58df77d6deecae93e6fb918844497fe
ARG VERSION
ARG SRC_SHA256=9308c90af2e47460136cae51b3bc0c6b777f66b477a30df6dc03da49555e1bdf

FROM ${NODE} AS build
ARG VERSION
ARG SRC_SHA256
ARG SOURCE_DATE_EPOCH
ENV CI=true COREPACK_ENABLE_DOWNLOAD_PROMPT=0 npm_config_store_dir=/pnpm-store
RUN corepack enable
ADD --checksum=sha256:${SRC_SHA256} https://github.com/cpvalente/ontime/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /build
RUN tar -xzf /src.tgz --strip-components=1
RUN --mount=type=cache,target=/pnpm-store --mount=type=cache,target=/root/.cache/node/corepack \
    pnpm install --frozen-lockfile \
 && pnpm build:docker
# The runtime layout of upstream's Dockerfile; /data is owned by the runtime user so a fresh volume is writable.
RUN mkdir -p /out/app /out/data \
 && cp -a apps/client/build /out/app/client \
 && cp -a apps/server/dist /out/app/server \
 && cp -a apps/server/src/external /out/app/external \
 && cp -a apps/server/src/user /out/app/user \
 && cp -a apps/server/src/html /out/app/html \
 && cp LICENSE.md /out/app/ \
 && find /out/app -type f -name '*.map' -delete \
 && chown 65532:65532 /out/data \
 && find /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

FROM ${BASE}
LABEL org.opencontainers.image.licenses="GPL-3.0-or-later"
WORKDIR /app
COPY --from=build /out/app /app
COPY --from=build --chown=65532:65532 /out/data /data
ENV NODE_ENV=docker ONTIME_DATA=/data/
USER 65532:65532
VOLUME /data
EXPOSE 4001/tcp 8888/udp 9999/udp
CMD ["server/docker.cjs"]

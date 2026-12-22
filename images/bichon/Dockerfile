# syntax=docker/dockerfile:1
# Bichon (Community edition) from the release source tarball: the web UI built with pnpm, then the server, CLI and
# admin binaries built as upstream's release does (embedded web UI, jemalloc) as static musl binaries on distroless
# static. Left out: upstream's Ubuntu 24.04 base, apt, curl, tini (nothing here forks a shell) and its HEALTHCHECK
# (probe GET /healthz from outside). Upstream's `strip = true` is overridden to keep symbol tables for eBPF
# profiling, with frame pointers. Runs as 65532 (upstream's example uses 1000); /data is owned by it.
#   /usr/bin/bichon-server   (cwd /data, BICHON_ROOT_DIR=/data, port 15630)
ARG NODE=node:24.22.1-trixie-slim@sha256:89c5244bc22a9bc3287d89ebc7e49b9cb5bb84cd40e6175ac3421d5a9f68b95a
ARG RUST=rust:1.100.1-alpine3.24@sha256:32e43b6a08f287871bc66c9ef95d5e0f6cb5e0db05a6aad97f35c3fea831a0e7
ARG VERSION
ARG SRC_SHA256=ded39e4a1cab3b1c3b32f710f6c4999d3f2bbe0d58fba2f03adeeeb00c5d6826
# renovate: datasource=npm depName=pnpm
ARG PNPM_VERSION=10.18.3
# Short commit the ${VERSION} tag points at: crates/server/build.rs runs `git rev-parse` (the tarball has no .git).
ARG BICHON_COMMIT=bd61556

# ---- web: the UI bundle the server embeds ----
FROM --platform=$BUILDPLATFORM ${NODE} AS web
ARG VERSION
ARG SRC_SHA256
ARG PNPM_VERSION
ENV CI=true npm_config_store_dir=/pnpm-store
ADD --checksum=sha256:${SRC_SHA256} https://github.com/rustmailer/bichon/archive/refs/tags/${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1 \
 && npm install -g --no-audit --no-fund pnpm@${PNPM_VERSION}
WORKDIR /src/web
RUN --mount=type=cache,target=/pnpm-store pnpm install --frozen-lockfile \
 && pnpm run build \
 && rm -rf node_modules

# ---- build: server, CLI and admin ----
FROM ${RUST} AS build
ARG BICHON_COMMIT
ENV CARGO_HOME=/cargo RUSTFLAGS="-C force-frame-pointers=yes -C target-cpu=x86-64-v3" CARGO_PROFILE_RELEASE_STRIP=debuginfo \
    OPENSSL_STATIC=1 OPENSSL_NO_VENDOR=1
RUN apk add --no-cache musl-dev make cmake perl openssl-dev openssl-libs-static pkgconf
# build.rs also looks for pnpm; without it, it keeps the web/dist built above.
RUN printf '#!/bin/sh\necho %s\n' "$BICHON_COMMIT" > /usr/local/bin/git && chmod +x /usr/local/bin/git
COPY --from=web /src /src
WORKDIR /src
RUN --mount=type=cache,target=/cargo/registry --mount=type=cache,target=/cargo/git \
    --mount=type=cache,target=/src/target \
    cargo build --release --locked \
 && install -D target/release/bichon-server target/release/bichon-cli target/release/bichon-admin -t /out \
 && install -d -o 65532 -g 65532 /out/data

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
LABEL org.opencontainers.image.licenses="AGPL-3.0-only"
COPY --from=build /out/bichon-server /usr/bin/bichon-server
COPY --from=build /out/bichon-cli /usr/bin/bichon-cli
COPY --from=build /out/bichon-admin /usr/bin/bichon-admin
COPY --from=build /src/LICENSE /src/third-party-licenses /usr/share/licenses/bichon/
COPY --from=build --chown=65532:65532 /out/data /data
ENV BICHON_ROOT_DIR=/data
WORKDIR /data
USER 65532:65532
VOLUME /data
EXPOSE 15630
ENTRYPOINT ["/usr/bin/bichon-server"]

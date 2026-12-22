# syntax=docker/dockerfile:1
# static-web-server from the release source tarball as a static musl binary on distroless static, built as upstream's
# release does (fat LTO, one codegen unit, panic=abort, mimalloc) but without its default features: no TLS/HTTP2 (a
# proxy terminates TLS), compression, directory listing, basic auth, fallback page or metrics, so those code paths
# are not in the binary. Left out: upstream's scratch image, its /public sample page and port 80. Upstream's
# `strip = true` is overridden to keep symbol tables for eBPF profiling, with frame pointers. One patch (see
# patches/) keeps custom Cache-Control rules off error responses. Runs as 65532 on port 8080; mount the content
# read-only at /public.
#   /static-web-server   (config /etc/static-web-server/config.toml, root /public)
FROM rust:1.100.1-alpine3.24@sha256:32e43b6a08f287871bc66c9ef95d5e0f6cb5e0db05a6aad97f35c3fea831a0e7 AS build
ARG VERSION
ENV CARGO_HOME=/cargo RUSTFLAGS="-C force-frame-pointers=yes -C target-cpu=x86-64-v3" CARGO_PROFILE_RELEASE_STRIP=debuginfo
RUN apk add --no-cache musl-dev patch
ADD --checksum=sha256:69b3532a808a6c06b0c0c83a17f0b810cc6a74c1da8d1ab3c3012399ccc424c6 https://github.com/static-web-server/static-web-server/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1
COPY patches/ /patches/
RUN patch -p1 < /patches/custom-headers-no-cache-on-errors.patch
RUN --mount=type=cache,target=/cargo/registry --mount=type=cache,target=/cargo/git \
    --mount=type=cache,target=/src/target \
    cargo build --release --locked --no-default-features \
 && install -D target/release/static-web-server -t /out \
 && install -d /out/public

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
LABEL org.opencontainers.image.licenses="MIT OR Apache-2.0"
COPY --from=build /out/static-web-server /static-web-server
COPY --from=build /src/LICENSE-MIT /src/LICENSE-APACHE /usr/share/licenses/static-web-server/
COPY --from=build /out/public /public
COPY config.toml /etc/static-web-server/config.toml
ENV SERVER_CONFIG_FILE=/etc/static-web-server/config.toml
WORKDIR /
USER 65532:65532
EXPOSE 8080
# Upstream's stop signal (graceful shutdown).
STOPSIGNAL SIGQUIT
ENTRYPOINT ["/static-web-server"]

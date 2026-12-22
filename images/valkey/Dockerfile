# syntax=docker/dockerfile:1
# Valkey from the official source tarball on distroless cc (glibc), built like valkey-io/valkey-container
# (TLS on the base's libssl3, static zstd, fast_float, bundled jemalloc, protected mode off by default).
# Left out: systemd notify (no systemd in the image), valkey-benchmark, valkey-check-*, valkey-sentinel,
# Debian, shell, gosu and docker-entrypoint.sh (the image starts as uid 999 directly), tini.
# Symbol table kept, frame pointers on (valkey's Makefile adds -fno-omit-frame-pointer at -O3).
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS build
ARG VERSION
ARG SOURCE_DATE_EPOCH
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends dpkg-dev g++ gcc libc6-dev libssl-dev libzstd-dev make pkg-config
ADD --checksum=sha256:3f9c5968701a17f16497f77396e2d1ea658c65533a455a0584d7d93fb6c072c8 \
    https://github.com/valkey-io/valkey/archive/refs/tags/${VERSION}.tar.gz /src.tgz
WORKDIR /src
# Protected mode off, as upstream's image: published ports are explicit under Docker, and with it on a
# container on a bridge network refuses its peers. Done in the source because any argument to
# valkey-server replaces the whole default configuration. jemalloc is configured as Debian does
# (4 KiB pages, 2 MiB huge pages) so it runs on hosts with other page sizes.
RUN tar xzf /src.tgz --strip-components=1 \
 && grep -E '^ *createBoolConfig[(]"protected-mode",.*, *1 *,.*[)],$' src/config.c \
 && sed -ri 's!^( *createBoolConfig[(]"protected-mode",.*, *)1( *,.*[)],)$!\10\2!' src/config.c \
 && grep -E '^ *createBoolConfig[(]"protected-mode",.*, *0 *,.*[)],$' src/config.c \
 && flags="--build=$(dpkg-architecture --query DEB_BUILD_GNU_TYPE) --with-lg-page=12 --with-lg-hugepage=21" \
 && grep -F 'cd jemalloc && ./configure ' deps/Makefile \
 && sed -ri "s!cd jemalloc && ./configure !&$flags !" deps/Makefile \
 && export BUILD_TLS=yes BUILD_ZSTD=yes USE_FAST_FLOAT=yes CFLAGS="-march=x86-64-v3 -mtune=alderlake" \
 && make -j"$(nproc)" all \
 && install -D src/valkey-server src/valkey-cli -t /out/usr/local/bin \
 && strip --strip-debug /out/usr/local/bin/* \
 && ln -s valkey-cli /out/usr/local/bin/redis-cli \
 && mkdir -m 755 /out/data

FROM gcr.io/distroless/cc-debian13@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a
# The ldd closure (libc, libm, libssl3, libcrypto3) is in the base; build and base both carry the same
# OpenSSL 3.5 series. zstd is linked statically.
COPY --from=build /out/usr/local/bin/valkey-server /usr/local/bin/valkey-server
COPY --from=build /out/usr/local/bin/valkey-cli /usr/local/bin/valkey-cli
# redis-cli: compatibility name, as in upstream's image.
COPY --from=build /out/usr/local/bin/redis-cli /usr/local/bin/redis-cli
COPY --from=build --chown=999:999 /out/data /data
ENV PATH=/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
USER 999:999
WORKDIR /data
VOLUME /data
EXPOSE 6379
# No config file and no flags: valkey's built-in defaults (RDB snapshots, no AOF), as upstream's image.
# Unlike upstream there is no entrypoint script: a command replaces CMD whole, so write
# `command: ["valkey-server", "--appendonly", "yes"]`, not just the flags.
CMD ["valkey-server"]

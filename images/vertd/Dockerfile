# syntax=docker/dockerfile:1
# vertd (VERT's conversion daemon: a Rust HTTP/WebSocket wrapper around the ffmpeg and ffprobe CLIs) on
# distroless cc. VERT publishes no tags, so the source is pinned by commit (image.yml build-arg COMMIT).
# CPU-only detection variant: Intel hardware encoding works through VA-API (iHD media driver) when the host
# passes /dev/dri and VERTD_FORCE_GPU=intel is set; see README. Upstream's image is Debian forky with
# ffmpeg, Mesa (LLVM, GL, Vulkan loader), libglvnd and curl; none of the Mesa/GL stack is shipped here, so
# vertd's wgpu auto-detection finds no adapter and falls back to CPU unless the GPU is forced.
# ffmpeg is Debian trixie's (the same full-codec build upstream's apt installs), taken as its shared-library
# closure (ldd) minus whatever distroless cc already carries, plus the iHD VA-API driver and libva.
ARG RUST=rust:1.100-slim-trixie@sha256:996ea1f6b13cbc7c6af06cca5e109a178aadc9717bfcd58ca64240f9bbc15e7c
ARG DEBIAN=debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
ARG CC=gcr.io/distroless/cc-debian13@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a

FROM scratch AS src
ARG COMMIT
ADD https://github.com/VERT-sh/vertd.git#${COMMIT} /

FROM ${CC} AS base

# ---- vertd: cargo build, release profile with LTO; frame pointers kept for eBPF profiling ----
FROM ${RUST} AS build
ARG SOURCE_DATE_EPOCH
ENV CARGO_PROFILE_RELEASE_LTO=true CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 CARGO_PROFILE_RELEASE_STRIP=debuginfo \
    RUSTFLAGS="-C force-frame-pointers=yes -C target-cpu=x86-64-v3 --remap-path-prefix=/build=/src"
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends pkg-config libssl-dev
WORKDIR /build
COPY --from=src / ./
RUN --mount=type=cache,target=/usr/local/cargo/registry --mount=type=cache,target=/build/target \
    cargo build --release --locked \
 && install -D target/release/vertd /out/vertd

# ---- rootfs: ffmpeg + iHD driver library closure, minus what the base already has ----
FROM ${DEBIAN} AS rootfs
ARG SOURCE_DATE_EPOCH
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends ffmpeg intel-media-va-driver libva-drm2
COPY --from=base / /base
COPY --from=build /out/vertd /usr/local/bin/vertd
RUN set -eu; \
    d=/usr/lib/x86_64-linux-gnu; \
    { for f in /usr/bin/ffmpeg /usr/bin/ffprobe /usr/local/bin/vertd $d/dri/iHD_drv_video.so; do ldd "$f"; done; } \
      | awk '$3 ~ /^\// {print $3}' | sed 's|^/lib/|/usr/lib/|' | sort -u > /libs.txt; \
    mkdir -p /out/usr/bin /out/usr/lib/x86_64-linux-gnu/dri /out/app /out/var/lib/dpkg/status.d; \
    cp /usr/bin/ffmpeg /usr/bin/ffprobe /usr/local/bin/vertd /out/usr/bin/; \
    cp -L $d/dri/iHD_drv_video.so /out/usr/lib/x86_64-linux-gnu/dri/; \
    : > /copied.txt; \
    while read -r l; do [ -e "/base$l" ] || { cp -L --parents "$l" /out; echo "$l" >> /copied.txt; }; done < /libs.txt; \
# Package metadata for the copied files, in distroless's status.d layout, so scanners and SBOMs see them.
    dpkg -S /usr/bin/ffmpeg /usr/bin/ffprobe $d/dri/iHD_drv_video.so $(cat /copied.txt) 2> /dev/null \
      | sed 's/:.*//; s/:amd64$//' | sort -u | xargs dpkg-query -s \
      | awk -v dir=/out/var/lib/dpkg/status.d 'BEGIN { RS = ""; ORS = "\n" } { split($0, a, "\n"); n = a[1]; sub(/^Package: /, "", n); print $0 > (dir "/" n) }'; \
    du -sh /out; wc -l /libs.txt /copied.txt; ls /out/var/lib/dpkg/status.d | wc -l

FROM ${CC}
COPY --from=rootfs /out/usr /usr
COPY --from=rootfs /out/var/lib/dpkg/status.d /var/lib/dpkg/status.d
COPY --from=rootfs --chown=65532:65532 /out/app /app
WORKDIR /app
USER 65532:65532
EXPOSE 24153
# vertd looks for ffmpeg/ffprobe on PATH and writes input/, output/ and permanent/ under /app (mount a
# tmpfs or volume there with --read-only). Intel iGPU: VERTD_FORCE_GPU=intel, /dev/dri, render group.
ENTRYPOINT ["vertd"]

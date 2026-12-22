# syntax=docker/dockerfile:1
# AIOStreams from the tagged source release, built like upstream (pnpm workspace, prod dependencies only)
# but on a checksummed source archive and a tag instead of the moving `nightly` branch build. The runtime
# layout is upstream's: distroless Node, the Rust engine release binary, a static `impersonate` helper, a
# trimmed static ffprobe and a preloaded mimalloc. Left out of the final stage: busybox sh and wget (only
# upstream's HEALTHCHECK and compose probes use them; Node, ffprobe, engine and impersonate are spawned
# directly), the pnpm manifests, patches, scripts/, TypeScript sources, sourcemaps and typings, and the
# package trees of the desktop/android/smart-tv/docs apps. Runs as 65532 (upstream runs as root). See README.md.
#   node /app/packages/server/dist/server.js   (cwd /app, data in /app/data, port 3000)
ARG NODE=node:24.22.1-trixie-slim@sha256:89c5244bc22a9bc3287d89ebc7e49b9cb5bb84cd40e6175ac3421d5a9f68b95a
ARG GOLANG=golang:1.26-alpine@sha256:4d2cf55d41880773be5cf6ad35fbdd53d3555d44e476a7892594482eac973bbe
ARG DEBIAN=debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
ARG DEBIAN12=debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e
ARG BASE=gcr.io/distroless/nodejs24-debian13:nonroot@sha256:5fdb66b60fd1637afb585b529db7d4a3c58df77d6deecae93e6fb918844497fe
ARG VERSION
ARG SRC_SHA256=17029b1f04dd3ce05bc9a572cad32487d04ae40908990bdb650e3cdbf0424c24
# Commit and committer date of the v${VERSION} tag, for resources/metadata.json (upstream's CI generates it
# from git, which the source archive does not carry); bump together with VERSION and SRC_SHA256.
ARG SRC_COMMIT=dace709f6f7390d0395cfed2e18812538961ee2c
ARG SRC_COMMIT_TIME=2026-12-15T13:57:26.000Z
ARG ENGINE_VERSION=v1.2.11
ARG ENGINE_SHA256=dba06012ab9e6ecb274fdcb2233bc546af051e807d5d76f925011bccea9f8390
ARG IMPERSONATE_VERSION=v0.1.2
ARG IMPERSONATE_SHA256=5a83d89c5f461c004114a97d460b2ddb88c330355cbfe2aa187770103150ac80
ARG FFMPEG_VERSION=8.1.3
ARG FFMPEG_SHA256=7138d28c96d9d3e3af4ee3d8cad72741f8ffb40da90c1112235dea3ecd3178a3

# ---- app: install, build, then production install and the files the server reads at run time ----
FROM ${NODE} AS app
ARG VERSION
ARG SRC_SHA256
ARG SRC_COMMIT
ARG SRC_COMMIT_TIME
ARG SOURCE_DATE_EPOCH
ENV CI=true COREPACK_ENABLE_DOWNLOAD_PROMPT=0 npm_config_store_dir=/pnpm-store
# Toolchain for native addons without a prebuilt binary for this platform (compiled by node-gyp).
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends python3 make g++ \
 && corepack enable
ADD --checksum=sha256:${SRC_SHA256} https://github.com/Viren070/AIOStreams/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /build
RUN tar -xzf /src.tgz --strip-components=1 \
 && rm -rf packages/android packages/desktop packages/docs packages/smart-tv
# ws 8.22.0 (GHSA-37g9-w4hg-h9qr, fixed in 8.23.0) is pinned by the lockfile; the override moves it to the
# latest 8.x. The production install is filtered to the server and its workspace dependencies: the UI
# packages' dependencies (react-icons alone is 80 MB) are only needed to build the bundles.
RUN --mount=type=cache,target=/pnpm-store --mount=type=cache,target=/root/.cache/node/corepack \
    printf '\noverrides:\n  ws: 8.23.3\n' >> pnpm-workspace.yaml \
 && pnpm install --no-frozen-lockfile \
 && pnpm run build \
 && rm -rf node_modules packages/*/node_modules \
 && pnpm install --prod --frozen-lockfile --filter '@aiostreams/server...'
# scripts/generateMetadata.cjs (channel stable) minus the git calls: the status API and logs report these.
RUN node -e "const {version,description}=require('./package.json'),e=process.env,d=new Date(e.SOURCE_DATE_EPOCH*1000).toISOString();require('fs').writeFileSync('resources/metadata.json',JSON.stringify({version,description,tag:'v'+version,channel:'stable',commitHash:e.SRC_COMMIT.slice(0,8),buildTime:d,commitTime:e.SRC_COMMIT_TIME},null,2))"
RUN mkdir -p /out/data /out/app/packages/core /out/app/packages/server \
 && cp package.json LICENSE /out/app/ \
 && cp packages/core/package.json /out/app/packages/core/ \
 && cp packages/server/package.json /out/app/packages/server/ \
 && cp -a packages/core/dist /out/app/packages/core/dist \
 && cp -a packages/server/dist /out/app/packages/server/dist \
 && cp -a packages/server/src/static /out/app/packages/server/dist/static \
 && mkdir -p /out/app/packages/frontend /out/app/packages/web \
 && cp -a packages/frontend/dist /out/app/packages/frontend/dist \
 && cp -a packages/web/dist /out/app/packages/web/dist \
 && cp -a resources /out/app/resources \
 && cp -a node_modules /out/app/node_modules \
 && cp -a packages/core/node_modules /out/app/packages/core/node_modules \
 && cp -a packages/server/node_modules /out/app/packages/server/node_modules
WORKDIR /out/app
RUN find . -type d \( -name test -o -name tests -o -name __tests__ -o -name docs -o -name .github \) -prune -exec rm -rf {} + \
 && find . -type f \( -name '*.map' -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.md' -o -name '*.markdown' \) -delete \
 && find . -type f \( -name '*.o' -o -name '*.a' -o -name '*.tsbuildinfo' \) -delete \
 && find . -type d \( -name obj.target -o -name .deps \) -prune -exec rm -rf {} + \
 && for d in node_modules/.pnpm/better-sqlite3@*/node_modules/better-sqlite3 node_modules/.pnpm/sqlite3@*/node_modules/sqlite3; do \
      if [ -d "$d" ]; then rm -rf "$d/deps" "$d/src" "$d/binding.gyp"; fi; done \
 && find node_modules/.pnpm -path '*/better-sqlite3/prebuilds/*' -type f ! -name linux-x64.node -delete \
 && find node_modules/.pnpm -path '*/bcrypt/prebuilds/*' -type f ! -path '*/linux-x64/*' -delete \
 && find node_modules/.pnpm -path '*/bcrypt/prebuilds/*' -name '*.musl.node' -delete \
 && find node_modules/.pnpm -path '*/fsmux-fuse/native/*.node' ! -name '*linux-x64-gnu*' -delete \
 && cd packages/core \
 && node --input-type=module -e "await import('better-sqlite3'); await import('bcrypt'); console.log('native addons load')"
RUN du -sk node_modules/.pnpm/* 2>/dev/null | sort -rn | head -25; du -sk /out/app/* /out/app/packages/*; find /out/app/node_modules/.pnpm -name '*.node' | head -30
RUN find /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

# ---- impersonate: static Go helper (TLS fingerprint impersonation), built from the tag with two modules
# raised past Trivy HIGH findings (x/net v0.63.0, klauspost/compress v1.17.4 as pinned by v0.1.2) ----
FROM ${GOLANG} AS impersonate
ARG IMPERSONATE_VERSION
ARG IMPERSONATE_SHA256
ADD --checksum=sha256:${IMPERSONATE_SHA256} https://github.com/AIOStreams/impersonate/archive/refs/tags/${IMPERSONATE_VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    tar -xzf /src.tgz --strip-components=1 \
 && go get golang.org/x/net@v0.65.0 github.com/klauspost/compress@v1.21.0 \
 && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GOAMD64=v3 go build -trimpath -buildvcs=false -ldflags="-s -w -buildid=" \
      -o /out/impersonate ./cmd/impersonate

# ---- engine: the Rust release binary (glibc, so the preloaded mimalloc applies) ----
FROM ${DEBIAN} AS engine
ARG ENGINE_VERSION
ARG ENGINE_SHA256
ARG SOURCE_DATE_EPOCH
ADD --checksum=sha256:${ENGINE_SHA256} \
    https://github.com/AIOStreams/engine/releases/download/${ENGINE_VERSION}/aiostreams-engine-linux-amd64.tar.gz /engine.tgz
RUN mkdir /out && tar -xzf /engine.tgz -C /out aiostreams-engine && touch -d "@$SOURCE_DATE_EPOCH" /out/aiostreams-engine

# ---- mimalloc 2.0 from Debian 12, as upstream: mimalloc 3 (Debian 13) held ~100 MB more at idle in CI ----
FROM ${DEBIAN12} AS mimalloc
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends libmimalloc2.0 \
 && mkdir /out && cp -L /usr/lib/x86_64-linux-gnu/libmimalloc.so.2 /out/libmimalloc.so

# ---- ffprobe: only the demuxers/parsers/decoders AIOStreams probes with; zlib linked statically ----
FROM ${DEBIAN} AS ffprobe
ARG FFMPEG_VERSION
ARG FFMPEG_SHA256
ARG SOURCE_DATE_EPOCH
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends xz-utils gcc libc6-dev make zlib1g-dev \
 && rm /usr/lib/*/libz.so
ADD --checksum=sha256:${FFMPEG_SHA256} https://ffmpeg.org/releases/ffmpeg-${FFMPEG_VERSION}.tar.xz /ffmpeg.tar.xz
WORKDIR /src
RUN tar -xJf /ffmpeg.tar.xz --strip-components=1 \
 && ./configure \
    --disable-everything --disable-autodetect --disable-doc --disable-debug \
    --disable-programs --enable-ffprobe \
    --disable-avdevice --disable-avfilter --disable-swscale --disable-swresample \
    --disable-x86asm --enable-zlib \
    --enable-protocol=file,http,tcp \
    --enable-demuxer=asf,avi,flv,matroska,mov,mpegps,mpegts,ogg \
    --enable-parser=aac,aac_latm,ac3,av1,dca,dvbsub,dvdsub,flac,h264,hevc,mlp,mpeg4video,mpegaudio,mpegvideo,opus,vc1,vorbis,vp8,vp9 \
    --enable-decoder=aac,aac_latm,ac3,alac,dca,eac3,flac,mlp,mp2,mp3,opus,truehd,vorbis,pcm_bluray,pcm_dvd,pcm_s16le,pcm_s24le,h264,hevc,mpeg2video,mpeg4,vc1,vp8,vp9,ass,ssa,subrip,srt,webvtt,movtext,pgssub,dvdsub,dvbsub \
 && make -j"$(nproc)" ffprobe \
 && strip --strip-debug ffprobe \
 && mkdir /out && cp ffprobe /out/ffprobe && touch -d "@$SOURCE_DATE_EPOCH" /out/ffprobe

FROM ${BASE}
LABEL org.opencontainers.image.licenses="AGPL-3.0-only"
WORKDIR /app
COPY --from=mimalloc /out/libmimalloc.so /usr/local/lib/libmimalloc.so
COPY --from=ffprobe /out/ffprobe /usr/local/bin/ffprobe
COPY --from=impersonate /out/impersonate /usr/local/bin/impersonate
COPY --from=engine /out/aiostreams-engine /usr/local/bin/aiostreams-engine
COPY --from=app /out/app /app
COPY --from=app --chown=65532:65532 /out/data /app/data
# Upstream's settings: preloaded mimalloc, small young generation, `gc` exposed for the server's own GC calls.
# Added: mimalloc returns freed pages to the OS at once (reset_delay in 2.0, purge_delay in 2.1+; CI measured
# 136 MiB vs 150-175 MiB resident 28 s after start in two runs each).
ENV LD_PRELOAD=/usr/local/lib/libmimalloc.so \
    MIMALLOC_RESET_DELAY=0 \
    MIMALLOC_PURGE_DELAY=0 \
    NODE_OPTIONS="--max-semi-space-size=8 --expose-gc"
EXPOSE 3000
VOLUME /app/data
USER 65532:65532
CMD ["/app/packages/server/dist/server.js"]

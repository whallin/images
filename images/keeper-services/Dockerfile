# syntax=docker/dockerfile:1
# keeper.sh "services" image (api + cron + worker + web in one container) repacked. The web build bakes in
# content from a private submodule (keeperdotsh/seo), so it cannot be rebuilt from source here: the app
# files (/app, the Bun runtime, ICU timezone data) are taken from the official image and pruned, and the
# runtime around them is replaced. Upstream: debian:bookworm-slim + apt (curl, xz-utils, ca-certificates) +
# s6-overlay + bash run scripts, running as root and dropping to uid 10001 per service.
# Here: distroless cc (glibc + libstdc++ for Bun) and a ~2 MiB static Go supervisor (supervisor/main.go) that
# does what the s6 tree does: migrations first, then api, cron, worker and web (restarted a second after
# they exit), stopping them all on SIGTERM. Runs as 65532 (nothing is written to disk: state is in
# PostgreSQL and Redis). No shell, curl, apt or HEALTHCHECK (check http://:3000/ from outside).
# Ports: 3000 web, 3001 api. Needs DATABASE_URL, REDIS_URL, BETTER_AUTH_SECRET, BETTER_AUTH_URL.
ARG GO=golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa
ARG BASE=gcr.io/distroless/cc-debian13:nonroot@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a

FROM ghcr.io/ridafkih/keeper-services:2.34.15@sha256:ce8a1fe53ecc0087c4f0cf94343c0d75cebaf7f640ffb7e072f9f5a060a4fa2c AS upstream

# ---- prune: what a running container never reads (type declarations, markdown, source maps) ----
FROM upstream AS prune
RUN <<'PRUNE'
#!/bin/sh
set -eu
du -sk /app | sed 's/^/app before (KiB): /'
du -k -d2 /app | sort -rn | head -25
find /app/node_modules -type f \( -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.map' \
  -o -name '*.md' -o -name '*.markdown' \) -delete
find /app/node_modules -type d \( -name '.github' -o -name docs -o -name example -o -name examples \) -prune -exec rm -rf {} +
find /app -name '*.map' -delete
du -sk /app | sed 's/^/app after (KiB): /'
ls -la /usr/local/bin /usr/share/icu-timezone
PRUNE

# ---- supervisor: static Go binary ----
FROM --platform=$BUILDPLATFORM ${GO} AS supervisor
ARG TARGETARCH
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v1 GOTOOLCHAIN=local GOFLAGS=-mod=readonly
WORKDIR /src
COPY supervisor/ ./
RUN --mount=type=cache,target=/root/.cache/go-build \
    go vet ./... \
 && go build -trimpath -buildvcs=false -ldflags '-w -buildid=' -o /out/keeper-supervisor .

# ---- final ----
FROM ${BASE}
COPY --from=prune /usr/local/bin/bun /usr/local/bin/bun
COPY --from=prune /usr/share/icu-timezone /usr/share/icu-timezone
COPY --from=prune /app /app
COPY --from=supervisor /out/keeper-supervisor /usr/local/bin/keeper-supervisor
WORKDIR /app
ENV ENV=production \
    ICU_TIMEZONE_FILES_DIR=/usr/share/icu-timezone \
    API_PORT=3001 \
    VITE_API_URL=http://127.0.0.1:3001 \
    COMMERCIAL_MODE=false \
    WORKER_JOB_QUEUE_ENABLED=true
ARG VERSION
ENV VERSION=${VERSION}
EXPOSE 3000 3001
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/keeper-supervisor"]

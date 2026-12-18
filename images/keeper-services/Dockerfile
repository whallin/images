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
ARG BASE=gcr.io/distroless/cc-debian13@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a

FROM ghcr.io/ridafkih/keeper-services:2.34.15@sha256:ce8a1fe53ecc0087c4f0cf94343c0d75cebaf7f640ffb7e072f9f5a060a4fa2c AS upstream

# ---- prune: build and dev tooling that ended up in upstream's node_modules, then patch-level bumps of
# leaf packages Trivy flags (checksummed registry tarballs; same major, no new dependencies) ----
FROM upstream AS prune
ADD --checksum=sha256:7d3f3ca7848fb03438ce3311c11ca1b460e76514b1279725f5e75c43a2d0d902 https://registry.npmjs.org/seroval/-/seroval-1.6.8.tgz /fix/seroval.tgz
ADD --checksum=sha256:d69c04f1a100fc76ff8898cf76d448d311982710263ee7dc9117acf9836bee7f https://registry.npmjs.org/image-size/-/image-size-2.0.3.tgz /fix/image-size.tgz
ADD --checksum=sha256:515b5ab666558ed9a117483a310892aede54a68dd78f2d8db6604513e578571c https://registry.npmjs.org/picomatch/-/picomatch-4.0.4.tgz /fix/picomatch.tgz
ADD --checksum=sha256:f1e893d50ffcf6822c5cc1f5bcecf7b7967ecab3c4172133f8ed0a258c038b7f https://registry.npmjs.org/defu/-/defu-6.1.5.tgz /fix/defu.tgz
RUN <<'PRUNE'
#!/bin/sh
set -eu
du -sk /app | sed 's/^/app before (KiB): /'
# Not imported by the services at runtime: bundlers and their native binaries (esbuild, rolldown,
# lightningcss and the Go standard library inside esbuild's binaries), drizzle-kit (the migrator is drizzle-orm),
# tsx, Bun's type declarations. A missing import would fail the smoke test (web SSR, api, migrations).
for p in esbuild @esbuild @esbuild-kit drizzle-kit tsx vite rolldown @rolldown lightningcss \
  lightningcss-linux-x64-gnu lightningcss-linux-x64-musl bun-types; do
  find /app/node_modules -type d -path "*/node_modules/$p" -prune -exec rm -rf {} +
done
find /app/node_modules -type f \( -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.map' \
  -o -name '*.md' -o -name '*.markdown' \) -delete
find /app/node_modules -type d \( -name '.github' -o -name docs -o -name example -o -name examples \) -prune -exec rm -rf {} +
find /app -name '*.map' -delete
# Replace every copy of a package (the file name is the package name) with the fixed release.
for t in /fix/*.tgz; do
  n="${t##*/}"; n="${n%.tgz}"
  for d in $(find /app/node_modules -type d -path "*/node_modules/$n"); do
    echo "patching $d: $(grep -m1 '"version"' "$d/package.json")"
    rm -rf "$d"; mkdir "$d"; tar -xzf "$t" -C "$d" --strip-components=1
  done
done
du -sk /app | sed 's/^/app after (KiB): /'
du -k -d2 /app/node_modules | sort -rn | head -20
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

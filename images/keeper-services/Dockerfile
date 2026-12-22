# syntax=docker/dockerfile:1
# keeper.sh "services" image (api + cron + worker + web in one container) repacked. The web build bakes in
# content from a private submodule (keeperdotsh/seo), so it cannot be rebuilt from source here: the app
# files (/app, the Bun runtime, ICU timezone data) are taken from the official image and pruned, and the
# runtime around them is replaced. Upstream: debian:bookworm-slim + apt (curl, xz-utils, ca-certificates) +
# s6-overlay + bash run scripts, running as root and dropping to uid 10001 per service.
# Here: distroless cc (glibc + libstdc++ for Bun) and a ~2 MiB static Go supervisor (supervisor/main.go) that
# does what the s6 tree does (plus COMMIT_SHA from /commit-sha, upstream's ENV): migrations first, then api, cron, worker and web (restarted a second after
# they exit), stopping them all on SIGTERM. Runs as 65532 (nothing is written to disk: state is in
# PostgreSQL and Redis). No shell, curl, apt or HEALTHCHECK (check http://:3000/ from outside).
# Ports: 3000 web, 3001 api. Needs DATABASE_URL, REDIS_URL, BETTER_AUTH_SECRET, BETTER_AUTH_URL.
ARG GO=golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa
ARG BASE=gcr.io/distroless/cc-debian13@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a

FROM ghcr.io/ridafkih/keeper-services:2.34.16@sha256:d7d9125b2fdc3087dca271e89d08a97a24380dc67fc0d2c6a7ccc359eef04a67 AS upstream

# ---- prune: build and dev tooling that ended up in upstream's node_modules, then patch-level bumps of
# leaf packages Trivy flags (checksummed registry tarballs; same major, no new dependencies) ----
FROM upstream AS prune
ADD --checksum=sha256:7d3f3ca7848fb03438ce3311c11ca1b460e76514b1279725f5e75c43a2d0d902 https://registry.npmjs.org/seroval/-/seroval-1.6.8.tgz /fix/seroval.tgz
ADD --checksum=sha256:d69c04f1a100fc76ff8898cf76d448d311982710263ee7dc9117acf9836bee7f https://registry.npmjs.org/image-size/-/image-size-2.0.3.tgz /fix/image-size.tgz
ADD --checksum=sha256:515b5ab666558ed9a117483a310892aede54a68dd78f2d8db6604513e578571c https://registry.npmjs.org/picomatch/-/picomatch-4.0.4.tgz /fix/picomatch.tgz
ADD --checksum=sha256:f1e893d50ffcf6822c5cc1f5bcecf7b7967ecab3c4172133f8ed0a258c038b7f https://registry.npmjs.org/defu/-/defu-6.1.5.tgz /fix/defu.tgz
ADD --checksum=sha256:3e98bc34f56eac049f3bcc5c49927d7b064d3c997fc2a737f630e50c8f689aca https://registry.npmjs.org/fast-xml-parser/-/fast-xml-parser-5.5.6.tgz /fix/fast-xml-parser.tgz
ADD --checksum=sha256:4190b78c044077f3d3f3d867d3bb320f932b6b547d0734541e60fff1dca2d1ac https://registry.npmjs.org/fast-xml-builder/-/fast-xml-builder-1.1.7.tgz /fix/fast-xml-builder.tgz
# New dependency of the two fast-xml-* releases above (no dependencies of its own).
ADD --checksum=sha256:a501b52ebf8236b2264e98b23000ca67e30d0d6cbb2815a041e8b2c0e3818a36 https://registry.npmjs.org/path-expression-matcher/-/path-expression-matcher-1.6.2.tgz /new/path-expression-matcher.tgz
RUN <<'PRUNE'
#!/bin/sh
set -eu
du -sk /app | sed 's/^/app before (KiB): /'
# Not imported by the services at runtime: bundlers and their native binaries (esbuild, rolldown,
# lightningcss and the Go standard library inside esbuild's binaries), drizzle-kit (the migrator is drizzle-orm),
# tsx, Bun's type declarations, @electric-sql/pglite
# (devDependency of packages/auth and services/api, tests only). A missing import would fail the smoke test
# (web SSR, api, migrations).
for p in esbuild @esbuild @esbuild-kit drizzle-kit tsx vite rolldown @rolldown lightningcss \
  lightningcss-linux-x64-gnu lightningcss-linux-x64-musl bun-types postcss browserslist source-map-js \
  caniuse-lite electron-to-chromium baseline-browser-mapping node-releases update-browserslist-db @electric-sql/pglite; do
  find /app/node_modules -type d -path "*/node_modules/$p" -prune -exec rm -rf {} +
done
rmdir /app/node_modules/@electric-sql
find /app/node_modules -type f \( -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' -o -name '*.map' \
  -o -name '*.md' -o -name '*.markdown' \) -delete
find /app/node_modules -type d \( -name '.github' -o -name docs -o -name example -o -name examples \) -prune -exec rm -rf {} +
find /app -name '*.map' -delete
# nanoid 3 is postcss's; other majors stay.
for d in $(find /app/node_modules -type d -path '*/node_modules/nanoid'); do
  case "$(grep -m1 '"version"' "$d/package.json")" in *'"3.'*) rm -rf "$d" ;; esac
done
# Replace every copy of a package (the file name is the package name) with the fixed release.
for t in /fix/*.tgz; do
  n="${t##*/}"; n="${n%.tgz}"
  for d in $(find /app/node_modules -type d -path "*/node_modules/$n"); do
    echo "patching $d: $(grep -m1 '"version"' "$d/package.json")"
    rm -rf "$d"; mkdir "$d"; tar -xzf "$t" -C "$d" --strip-components=1
  done
done
mkdir /app/node_modules/path-expression-matcher
tar -xzf /new/path-expression-matcher.tgz -C /app/node_modules/path-expression-matcher --strip-components=1
# The services refuse to start without COMMIT_SHA, which upstream bakes in as an ENV (not inherited across
# stages): keep its value in a file for the supervisor to export.
printf '%s' "$COMMIT_SHA" > /commit-sha
du -sk /app | sed 's/^/app after (KiB): /'
du -k -d2 /app/node_modules | sort -rn | head -20
PRUNE

# Opt-in OIDC_ASSUME_EMAIL_VERIFIED=true (not upstream): treat the OIDC provider's emails as verified even when
# the userinfo has no email_verified=true (Cloudflare Access SaaS OIDC omits it), which better-auth requires to
# link an SSO login to an existing account (unable_to_link_account), both from settings and at sign-in. Patches
# isOidcEmailVerified in the api bundle (packages/auth/src/oidc.ts); `@local` emails stay unverified. Fails the
# build if upstream's code no longer matches. Unset or any other value: behaviour is upstream's.
RUN <<'ASSUME'
#!/bin/sh
set -eu
f=$(grep -l 'var isOidcEmailVerified' /app/services/api/dist/*.js)
[ "$(echo "$f" | wc -l)" = 1 ]
sed -i \
  -e 's/^  if (!trustEmailVerified) {$/  if (!trustEmailVerified \&\& process.env.OIDC_ASSUME_EMAIL_VERIFIED !== "true") {/' \
  -e 's/^  if (profile.email_verified !== true) {$/  if (profile.email_verified !== true \&\& process.env.OIDC_ASSUME_EMAIL_VERIFIED !== "true") {/' "$f"
[ "$(grep -c 'OIDC_ASSUME_EMAIL_VERIFIED' "$f")" = 2 ]
ASSUME

# ---- supervisor: static Go binary ----
FROM --platform=$BUILDPLATFORM ${GO} AS supervisor
ARG TARGETARCH
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v3 GOTOOLCHAIN=local GOFLAGS=-mod=readonly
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
COPY --from=prune /commit-sha /commit-sha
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

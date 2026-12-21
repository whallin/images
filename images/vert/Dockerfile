# syntax=docker/dockerfile:1
# VERT web frontend: the static SvelteKit build (WASM converters run in the browser), served by a ~5 MiB
# Go file server on scratch instead of nginx on Alpine. VERT publishes no tags or releases, so the source
# is pinned by commit (image.yml build-arg COMMIT) and `version` is that commit's date.
# The PUB_* values are compiled into the JavaScript at build time (SvelteKit static env). They are
# upstream's docker.yml defaults, so the page behaves like ghcr.io/vert-sh/vert (Stripe donation key,
# no Plausible), except PUB_VERTD_URL, which image.yml overrides (upstream default https://vertd.vert.sh). Override via image.yml build-args;
# a different vertd can also be added at run time under Settings in the web UI.
# Left out: nginx, Alpine, curl and upstream's HEALTHCHECK, source maps, arm64 (amd64 only here).
# The server replicates upstream's nginx/default.conf: try_files with /index.html fallback and the same
# security headers, on :8080 (non-root) instead of :80.
ARG BUN=oven/bun:1.4.5-debian@sha256:3dddea58e1f8f2240eca906b023fedb944f9a8352515a35309fd0c879fe00aaa
ARG GO=golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa

FROM scratch AS src
ARG COMMIT
ADD https://github.com/VERT-sh/VERT.git#${COMMIT} /

# ---- site: bun install from the lockfile, then the static build ----
FROM --platform=$BUILDPLATFORM ${BUN} AS site
ARG COMMIT
ARG PUB_ENV=production
ARG PUB_HOSTNAME=
ARG PUB_PLAUSIBLE_URL=
ARG PUB_VERTD_URL=https://vertd.vert.sh
ARG PUB_DISABLE_ALL_EXTERNAL_REQUESTS=false
ARG PUB_DISABLE_FAILURE_BLOCKS=false
ARG PUB_DONATION_URL=https://donations.vert.sh
ARG PUB_STRIPE_KEY=pk_live_51TlrPaFTPjkhEGBSu5Kwy5jJQYxcX5yUUHXiH5g7Xzvb0NKzDqbooc126HjlW35uUkfAgQN2ruEoCuyQynoxpKaA00ojFgQ116
ENV PUB_ENV=${PUB_ENV} PUB_HOSTNAME=${PUB_HOSTNAME} PUB_PLAUSIBLE_URL=${PUB_PLAUSIBLE_URL} \
    PUB_VERTD_URL=${PUB_VERTD_URL} PUB_DISABLE_ALL_EXTERNAL_REQUESTS=${PUB_DISABLE_ALL_EXTERNAL_REQUESTS} \
    PUB_DISABLE_FAILURE_BLOCKS=${PUB_DISABLE_FAILURE_BLOCKS} PUB_DONATION_URL=${PUB_DONATION_URL} \
    PUB_STRIPE_KEY=${PUB_STRIPE_KEY} SOURCE_COMMIT=${COMMIT}
WORKDIR /app
COPY --from=src /package.json /bun.lock ./
RUN --mount=type=cache,target=/root/.bun/install/cache \
    bun install --frozen-lockfile
COPY --from=src / ./
RUN bun run build \
 && find build -name '*.map' -delete

# ---- server: static Go binary ----
FROM --platform=$BUILDPLATFORM ${GO} AS server
ARG TARGETARCH
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v1 GOTOOLCHAIN=local GOFLAGS=-mod=readonly
WORKDIR /server
COPY server/ ./
RUN --mount=type=cache,target=/root/.cache/go-build \
    go vet ./... && go test ./... \
 && go build -trimpath -buildvcs=false -ldflags '-w -buildid=' -o /out/vert-static .

FROM scratch
COPY --from=server /out/vert-static /usr/local/bin/vert-static
COPY --from=site /app/build /srv/www
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["vert-static"]

# syntax=docker/dockerfile:1
# BentoPDF "simple" build (SIMPLE_MODE=true, as upstream's bentopdf-simple image) from the release source
# tarball, served by a small static Go server instead of nginx on scratch. server/main.go reproduces
# upstream's nginx.conf (redirects, try_files, cache lifetimes, on-the-fly gzip, pre-gzipped soffice.*.gz,
# the docs CSP, ROBOTS_NOINDEX) and serves the headers the build generates (security-headers*.conf:
# COOP same-origin and COEP credentialless, which the WASM tools need, plus the CSP), parsed at start.
# Left out: nginx, Alpine, the entrypoint scripts (DISABLE_IPV6 is moot: the server listens dual-stack;
# PORT and ROBOTS_NOINDEX are kept). Built with BASE_URL empty (root path), as upstream's default.
ARG NODE=node:26-trixie-slim@sha256:733cc443cf6497f7bbaa3e522c0367f36a806b53713eae68cbc28bfbc5e8849b
ARG GO=golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c
ARG VERSION
ARG SRC_SHA256=95b0bbbc798e550d6ad0aa59182a50c3e6ae64b79a360cf5a6a8888a06507525

# ---- the site: npm ci, then upstream's `build:with-docs` with SIMPLE_MODE ----
FROM ${NODE} AS site
ARG VERSION
ARG SRC_SHA256
ADD --checksum=sha256:${SRC_SHA256} https://github.com/alam00000/bentopdf/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /app
RUN tar xzf /src.tgz --strip-components=1
ENV HUSKY=0 SIMPLE_MODE=true DISABLE_GITHUB_STARS=false COMPRESSION_MODE=o \
    SITE_URL=https://www.bentopdf.com ALLOW_INDEXING=false BASE_URL= \
    NODE_OPTIONS=--max-old-space-size=3072
RUN --mount=type=cache,target=/root/.npm npm ci --no-audit --no-fund
RUN npm run build:with-docs \
 && find dist -type f \( -name '*.map' \) -delete \
 && ls security-headers.conf security-headers-docs.conf \
 && du -sk dist && find dist -type f -size +5000k | head -20

# ---- the server ----
FROM --platform=$BUILDPLATFORM ${GO} AS server
ARG TARGETARCH
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v1 GOTOOLCHAIN=local
WORKDIR /src
COPY server/ ./
RUN --mount=type=cache,target=/root/.cache/go-build \
    go vet ./... && go build -trimpath -buildvcs=false -ldflags "-w -buildid=" -o /out/bentopdf-server .

FROM scratch
COPY --from=server /out/bentopdf-server /usr/local/bin/bentopdf-server
COPY --from=site /app/security-headers.conf /etc/bentopdf/security-headers.conf
COPY --from=site /app/security-headers-docs.conf /etc/bentopdf/security-headers-docs.conf
COPY --from=site /app/dist /srv
ENV PORT=8080
EXPOSE 8080
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/bentopdf-server"]

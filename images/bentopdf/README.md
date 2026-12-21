# bentopdf

BentoPDF (client-side PDF tools, AGPL-3.0) built in simple mode from the release source, served by a small static Go server on `scratch`.

## Changed vs upstream

- Same site as `ghcr.io/alam00000/bentopdf-simple` (upstream's Dockerfile with `SIMPLE_MODE=true`, `npm run build:with-docs`, default build args, root path), built from the checksummed release tarball. Sourcemaps are dropped.
- nginx (`nginx-unprivileged:alpine-slim`) and the entrypoint scripts are replaced by `server/main.go`, a standard-library Go server that reproduces `nginx.conf`: the same 301 redirect rules in the same order, `try_files $uri $uri.html $uri/index.html`, the docs fallback and `404.html`, per-type cache lifetimes, gzip for text/JS/WASM/JSON, `soffice.*.gz` served as pre-compressed `application/wasm`/octet-stream, and `ETag`/`Last-Modified`/range support.
- The headers the build generates (`security-headers.conf`, `security-headers-docs.conf`: CSP, `Cross-Origin-Opener-Policy: same-origin`, `Cross-Origin-Embedder-Policy: credentialless`, which the WASM tools need) are copied to `/etc/bentopdf/` and parsed at start. `/docs` gets the docs CSP.
- Kept: `PORT` (default 8080), `ROBOTS_NOINDEX=true` (adds `X-Robots-Tag: noindex, follow`). Dropped: `DISABLE_IPV6` (the server listens dual-stack), `BASE_URL` (build arg, root path only, as upstream's default).
- `DISABLE_GITHUB_STARS=true` is set explicitly at build time (upstream's default is `false`). Upstream's simple mode already skips the GitHub star-count fetch and leaves `api.github.com` out of the CSP, so the built site should not change; this keeps it off if that behaviour changes.
- Runs as UID 65532, no shell, no package manager.

Left out: nginx behaviours nobody uses here (HTTP/2 and TLS are not served by upstream's config either; put a reverse proxy in front). gzip is level 6, not nginx's 9, and on the fly (upstream's default build also has no pre-compressed files). Note the 404 for unknown paths and the `/docs/` to `/docs` redirect are as upstream.

## Measured (CI, amd64 runner)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 503.4 | 0.13 | 2.9 |
| `ghcr.io/alam00000/bentopdf-simple:2.8.12` | 525.6 | 0.13 | 3.0 |

Gate: `enforce`, better on size and idle memory; ready time equal. The image is dominated by the site itself (about 490 MiB of WASM engines, docs, 20+ language pages), so only the nginx/Alpine share is saved.

## Running it

```yaml
services:
  bentopdf:
    image: ghcr.io/whallin/bentopdf:2.8.12-r2
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["8080:8080"]
    # environment: [ROBOTS_NOINDEX=true]
```

- No `tmpfs`, volumes or chown needed: nothing is written at runtime.
- Upstream runs as the `nginx` user (UID 101) from `quay.io/nginx/nginx-unprivileged` on port 8080, with no volumes, so migration is only the image line. Remove `DISABLE_IPV6` if set (ignored anyway).

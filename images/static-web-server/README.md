# static-web-server

[static-web-server](https://github.com/static-web-server/static-web-server) 2.44.4 (MIT OR Apache-2.0), built from the release source tarball and published as `ghcr.io/whallin/static-web-server`. Replaces `joseluisq/static-web-server:2.44.4`, configured for a read-only tree of brand assets (SVG, WOFF2, PNG, CSS) behind a CDN.

## Differences from upstream

- **Minimal build.** `--no-default-features`: no TLS/HTTP2, compression, directory listing, basic auth, fallback page or metrics in the binary. Static musl binary with fat LTO, one codegen unit and mimalloc as upstream's release; symbol table and frame pointers kept for profiling. `linux/amd64` only.
- **`gcr.io/distroless/static-debian13`** instead of `scratch`, non-root UID/GID 65532 (upstream runs as root on port 80). Port 8080.
- **Built-in config** `/etc/static-web-server/config.toml` (`SERVER_CONFIG_FILE`): root `/public`, hidden files and symlinks refused, `GET /health`, every success answered with `Cache-Control: public, max-age=604800, stale-while-revalidate=86400` (no `immutable`: filenames are not hashed), `Access-Control-Allow-Origin: *` and `X-Content-Type-Options: nosniff`, and `text/css; charset=utf-8`. Errors (404, 405) are `no-cache`. Other security headers are off. Override the file by mounting your own.
- **Patch** ([`patches/custom-headers-no-cache-on-errors.patch`](patches/custom-headers-no-cache-on-errors.patch)): a custom `Cache-Control` rule matches the request path even when the file is missing and would replace the 404's `no-cache`, which a CDN then caches. The rule now applies to 2xx and 304 only.
- **Gate: `report`.** Upstream's `scratch` image has no extra files, so ours may not beat it on every metric.

## Left out

Upstream's `/public` sample page and port 80.

## Running it

```yaml
services:
  assets:
    image: ghcr.io/whallin/static-web-server:2.44.4-r1
    user: "65532:65532"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["127.0.0.1:8096:8080"]
    volumes:
      - /mnt/user/appdata/assets:/public:ro
```

- Files must be readable by 65532 (world-readable is enough).
- Probe `GET /health` from outside; no `HEALTHCHECK` is declared.
- Compression is not compiled in; let the CDN compress.

## Security exceptions

None (no `.trivyignore`).

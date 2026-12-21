# vert

The VERT web frontend (https://github.com/VERT-sh/VERT): a static SvelteKit site whose file converters (ffmpeg, ImageMagick,
pandoc, vips and others) run as WASM in the visitor's browser. Built from source and served by a small static file server on `scratch`.
Upstream: `ghcr.io/vert-sh/vert:latest` (`nginx:stable-alpine`, listens on port 80, runs as root, `HEALTHCHECK` with curl).

## Changes vs upstream

- VERT publishes no tags or releases, so the source is pinned by commit (`build-args.COMMIT` in `image.yml`, fetched with `ADD git#<sha>`)
  and `version` is that commit's date (`2026.11.26`). Bump both together.
- nginx and Alpine are replaced by `vert-static` (`server/main.go`, about 5 MiB static Go binary, stdlib only) on `scratch`. It reproduces
  upstream's `nginx/default.conf`: files, a directory's `index.html`, `/index.html` fallback with 200 for SPA routes, and the same four
  security headers. Added: `Cache-Control: public, max-age=31536000, immutable` for `/_app/immutable/*` (hashed names), `no-cache`
  plus an ETag for everything else, and `405` for non-GET/HEAD. Like upstream's nginx it does not compress responses.
- Build: `bun install --frozen-lockfile` (upstream runs a non-frozen `bun install`), then `bun run build`, with the `PUB_*` build
  arguments set to upstream's `docker.yml` values (donation URL and Stripe key, Plausible off), except `PUB_VERTD_URL`.
  `*.map` source maps are deleted. `SOURCE_COMMIT` is set so the footer shows the commit hash without `.git`.
- `PUB_VERTD_URL` is set to `https://vertd.newgent.digital` in `build-args` (upstream's default is the public `https://vertd.vert.sh`),
  so this image sends video conversions to that server instead of a third party.
- `PUB_*` values are compiled into the JavaScript; they cannot be changed at run time. To bake in a different vertd, change
  `build-args.PUB_VERTD_URL` (and rebuild). Without rebuilding, a custom vertd URL (and headers) can be added under Settings in the UI.
- Left out: nginx, Alpine, curl, `HEALTHCHECK` (check `GET /` externally), arm64.
- Port is 8080 (non-root, UID 65532) instead of 80. Docker usually allows unprivileged binds to 80 as well; set `PORT=80` if you want that.

## Results

From CI. Gate: enforce, better on all three.

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 226.8 | 0.14 | 2.0 |
| `ghcr.io/vert-sh/vert:latest` | 264.6 | 0.16 | 5.2 |

The size is dominated by the site itself (the WASM converters); only the server (nginx plus Alpine) is gone. Not verified:
conversions in a real browser (CI checks the served files, headers, MIME types and SPA fallback, not the WASM modules running).
Cross-origin isolation headers are not set, because upstream's nginx does not set them either.

## Running it

```yaml
services:
  vert:
    image: ghcr.io/whallin/vert:2026.11.26-r2
    ports:
      - "3000:8080"          # upstream's image: container port 80
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    user: "65532:65532"
    restart: unless-stopped
```

No volume, tmpfs or chown is needed: the site is static and the server writes nothing. Upstream runs nginx as root with files in
`/usr/share/nginx/html` and config in `/etc/nginx/conf.d/default.conf`; none of that is used here, and there is no state, so
migration is an image swap plus the container port change (80 to 8080). Environment variables: `PORT` (default 8080),
`VERT_ADDR` (full listen address, overrides `PORT`), `VERT_ROOT` (default `/srv/www`).

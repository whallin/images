# homebox

[Homebox](https://github.com/sysadminsmedia/homebox) 0.27.1 (AGPL-3.0-only), the maintained sysadminsmedia fork, built from the checksummed release source tarball and published as `ghcr.io/whallin/homebox`. Replaces `ghcr.io/sysadminsmedia/homebox:0.27.1`; no source patches. Compared against that image.

## Differences from upstream

- **Static binary on `gcr.io/distroless/static-debian13`.** Built with `CGO_ENABLED=0` and `-tags nodynamic`, so the AVIF/WebP/HEIF image decoders use their built-in WASM fallback instead of loading `libwebp`/`libavif`/`libheif`/`libjxl`. No shell, package manager, `wget` or `mosquitto-clients` (`docker exec` into a shell is unavailable).
- **Non-root.** UID/GID `65532`; upstream's default image runs as root. Port `7745` is unprivileged.
- **No server-side print tools.** `HBOX_LABEL_MAKER_PRINT_COMMAND` needs a binary in the image (for example `brother_ql` or `lp`), and none is shipped. Print from the browser (the label dialog's browser or PDF/download destinations) or use `HBOX_LABEL_MAKER_LABEL_SERVICE_URL` with an external service.
- **Version and commit baked in** through `-ldflags`, as the tarball has no `.git`. Symbols kept, `-trimpath` on, source maps removed.
- **No `HEALTHCHECK`.** Probe `GET /api/v1/status` from outside.

Same runtime defaults as upstream: `HBOX_MODE=production`, data in `/data` (`homebox.db` in WAL mode, attachments), entrypoint `/app/api /data/config.yml` (the config file is optional). `linux/amd64` only.

## Running it

```yaml
services:
  homebox:
    image: ghcr.io/whallin/homebox:0.27.1-r1
    user: "65532:65532"
    read_only: true
    tmpfs: ["/tmp"]
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["7745:7745"]
    volumes:
      - /mnt/user/appdata/homebox:/data
    environment:
      HBOX_AUTH_API_KEY_PEPPER: change-me-openssl-rand-base64-48
      HBOX_OPTIONS_HOSTNAME: homebox.example.com
      HBOX_OPTIONS_TRUST_PROXY: "true"
```

- `HBOX_AUTH_API_KEY_PEPPER` (at least 32 bytes, `openssl rand -base64 48`) is mandatory in production mode: the app panics at start without it. Keep it stable; rotating it invalidates every API key.
- Everything persistent lives under `/data`; the `tmpfs` on `/tmp` only holds large multipart uploads and label PNGs.
- Chown existing data once, because upstream ran as root: `chown -R 65532:65532 /mnt/user/appdata/homebox`.
- `HBOX_OPTIONS_ALLOW_REGISTRATION=false` also blocks the first user's registration; create the first user, then set it. SSO logins still create accounts.

## Security exceptions

None (no `.trivyignore`).

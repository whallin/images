# gatus

[Gatus](https://github.com/TwiN/gatus) 5.38.0 (Apache-2.0), built from the release source tarball and published as `ghcr.io/whallin/gatus`. Replaces `twinproduction/gatus:v5.38.0`; no source patches.

## Differences from upstream

- **`gcr.io/distroless/static-debian13` instead of `scratch`.** Adds `/tmp`, zone data and a non-root user; still no shell, package manager or `curl`.
- **Non-root.** UID/GID 65532 (upstream runs as root). `/config` is owned by it.
- **Reproducible build.** CGO off (as upstream), `-trimpath`, empty build ID, `GOAMD64=v3`, symbol table kept for profiling. `linux/amd64` only.
- **Placeholder config.** `/config/config.yaml` only checks Gatus's own `/health` (memory storage) instead of upstream's example endpoints; mount your own over it.
- **Gate: `report`.** Upstream's `scratch` image has no extra files, so ours may not beat it on every metric.
- **Same runtime as upstream:** `/gatus`, `GATUS_CONFIG_PATH=/config/config.yaml`, web port 8080.

## Running it

```yaml
services:
  gatus:
    image: ghcr.io/whallin/gatus:5.38.0-r1
    user: "65532:65532"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["8080:8080"]
    volumes:
      - /mnt/user/appdata/gatus/config.yaml:/config/config.yaml:ro
```

- Probe `GET /health` from outside; no `HEALTHCHECK` is declared.
- `icmp://` endpoints need raw sockets and are not supported with `cap_drop: [ALL]`.
- With `storage.type: sqlite`, mount a writable directory for the database file and chown it to 65532.

## Security exceptions

None (no `.trivyignore`).

# beszel

[Beszel](https://github.com/henrygd/beszel) hub 0.21.2 (MIT), built from the release source tarball and published as `ghcr.io/whallin/beszel`. Replaces `henrygd/beszel:0.21.2`; no source patches. The agent is `ghcr.io/whallin/beszel-agent`.

## Differences from upstream

- **`gcr.io/distroless/static-debian13` instead of `scratch`.** Adds `/tmp`, zone data and a non-root user; still no shell, package manager or `curl`.
- **Non-root.** UID/GID 65532 (upstream runs as root). `/beszel_data` is owned by it.
- **Reproducible build.** `-trimpath`, empty build ID, `GOAMD64=v3`, symbol table kept for profiling. Web UI built with `npm ci` from upstream's lockfile. `linux/amd64` only.
- **Gate: `report`.** Upstream's `scratch` image is smaller and starts about as fast, because ours adds distroless's `/tmp`, zone data and non-root user.
- **Same runtime as upstream:** `/beszel serve --http=0.0.0.0:8090`, data in `/beszel_data`.

## Running it

```yaml
services:
  beszel:
    image: ghcr.io/whallin/beszel:0.21.2-r1
    user: "65532:65532"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["8090:8090"]
    volumes:
      - /mnt/user/appdata/beszel:/beszel_data
```

- Chown existing data once, because upstream ran as root: `chown -R 65532:65532 /mnt/user/appdata/beszel`.
- Probe `GET /api/health` from outside; no `HEALTHCHECK` is declared (`/beszel health --url http://localhost:8090` also works through `docker exec`).
- The hub generates its SSH key pair in `/beszel_data` on first start; agents are given the public key through `KEY`.

## Security exceptions

None (no `.trivyignore`).

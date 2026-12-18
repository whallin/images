# miniflux

[Miniflux](https://github.com/miniflux/v2) 2.3.6 (Apache-2.0), built from the release source tarball and published as `ghcr.io/whallin/miniflux`. Replaces `ghcr.io/miniflux/miniflux:2.3.6-distroless`; no source patches.

## Differences from upstream

- **Static binary on `gcr.io/distroless/static-debian13`.** Built with `CGO_ENABLED=0` (upstream's distroless image is `base-debian13` with glibc, which the pure-Go binary never loads). No shell, package manager or `curl`.
- **Version and commit baked in** through `-ldflags`, as the tarball has no `.git`; `miniflux -version` reports 2.3.6.
- **Not a PIE build** (upstream's `make miniflux` uses `-buildmode=pie`). Symbols kept, `-trimpath` on.
- **Same runtime as upstream:** UID/GID 65532, `LISTEN_ADDR=0.0.0.0:8080`, entrypoint `/usr/bin/miniflux`, configuration through environment variables. `linux/amd64` only.

## Measurements (CI, uncompressed image size)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 27.0 | 0.81 | 11.2 |
| `ghcr.io/miniflux/miniflux:2.3.6-distroless` | 48.4 | 0.82 | 13.1 |

Gate: `enforce`, smaller and lighter; start time is a tie.

## Running it

```yaml
services:
  miniflux:
    image: ghcr.io/whallin/miniflux:2.3.6-r1
    user: "65532:65532"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["8080:8080"]
    environment:
      DATABASE_URL: postgres://miniflux:<password>@db/miniflux?sslmode=disable
      RUN_MIGRATIONS: 1
```

- Needs PostgreSQL. Probe `GET /healthcheck` from outside; no `HEALTHCHECK` is declared (the image has no `curl`; `miniflux -healthcheck auto` also works through `docker exec`).
- The smoke test runs it with `--read-only`, `--cap-drop ALL` and `no-new-privileges`, so no `tmpfs` or capabilities are needed.

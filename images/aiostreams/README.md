# aiostreams

AIOStreams (AGPL-3.0), a Stremio addon aggregator, built from the tagged source release on `gcr.io/distroless/nodejs24-debian13:nonroot`.

## Tag, not nightly

The image deployed so far is `ghcr.io/viren070/aiostreams:nightly`, which tracks the `dev` branch and changes with every push. This image is pinned to a release: `2.39.2` (upstream tag `v2.39.2`, also upstream's `latest`). Moving from `nightly` to a release can mean going back to an older schema or feature set; AIOStreams keeps its configuration in the database in `/app/data`, so back that up before switching and test it first.

## Changed vs upstream

- Upstream's runtime is already distroless Node with the same layout (mimalloc preload, Rust engine, `impersonate`, trimmed `ffprobe`), and this recipe keeps that. Differences:
  - Built from a checksummed source archive of the tag, not a git checkout. `resources/metadata.json` (version, tag, commit) is written by the Dockerfile because upstream's CI generates it from git.
  - The production install is filtered to `@aiostreams/server` and its dependency `@aiostreams/core`. Upstream copies the whole workspace `node_modules`, which includes the web UI's build-only dependencies (react-icons alone is 80 MB). Other platforms' prebuilt addons (bcrypt, better-sqlite3, fsmux-fuse), the bundled SQLite sources, sourcemaps, typings, markdown and test directories are removed. The build checks that `better-sqlite3` and `bcrypt` still load.
  - No busybox `sh` or `wget`, and no `HEALTHCHECK`. Nothing the server runs uses them. Probe `GET /api/v1/status` from outside.
  - Not copied: the pnpm manifests, patches, `scripts/`, TypeScript sources, and the desktop, android, smart-tv and docs packages.
  - `ws` is overridden to 8.23.3 (the lockfile pins 8.22.0, which has a HIGH advisory, GHSA-37g9-w4hg-h9qr, fixed in 8.23.0). `impersonate` (Go) is built from its `v0.1.2` tag source with `golang.org/x/net` v0.65.0 and `github.com/klauspost/compress` v1.21.0, because the versions it pins have HIGH findings. Neither is a source change; both are dependency bumps and pass the smoke test.
  - `ffprobe` 8.1.3 and the engine release `v1.2.11` are checksummed and the same as upstream's. mimalloc is Debian 12's 2.0 build, as in upstream (Debian 13's mimalloc 3 used more memory in CI).
- Runs as UID/GID 65532 (`nonroot`); upstream's image runs as root.

Left out: `HEALTHCHECK`, busybox, arm64 (this repository builds linux/amd64 only).

## Measured (CI, amd64 runner)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 227.1 | 17.32 | 433.7 |
| `ghcr.io/viren070/aiostreams:v2.39.2` | 449.1 | 17.23 | 372.5 |

Gate: `enforce`, better on size only (about half). Ready time is on par. The gate samples memory 5 s after ready, while the server is still loading its datasets, and that number swings by 100 MB or more between runs of the same image (312 to 455 MiB for upstream across CI runs). In a separate comparison of both images, 28 s after start, ours was at 135-175 MiB and upstream at 178-203 MiB (two runs each, with the mimalloc delay settings above); 8 s after start ours was 40 MiB higher (280-335 vs 246-292 MiB). Treat idle memory as on par, with a higher transient peak at startup.

## Running it

```yaml
services:
  aiostreams:
    image: ghcr.io/whallin/aiostreams:2.39.2-r1
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    user: "65532:65532"
    ports: ["3000:3000"]
    environment:
      BASE_URL: https://aiostreams.example.com
      SECRET_KEY: ${SECRET_KEY}   # 64 hex characters, same value as before
    volumes:
      - ./aiostreams/data:/app/data   # chown -R 65532:65532 ./aiostreams/data first
```

- No `tmpfs` is needed: the server writes only under `/app/data` (SQLite database, `instance-id`, caches).
- Upstream (`ghcr.io/viren070/aiostreams`) runs as root with data in `/app/data` and listens on 3000. Same paths and port here, so an existing `/app/data` volume migrates by `chown -R 65532:65532`, or keep ownership and set `user: "0:0"`, or any uid that owns the volume via `user:`. Keep `SECRET_KEY` unchanged or stored configurations cannot be decrypted.
- Configuration is the same environment variables as upstream (`BASE_URL`, `SECRET_KEY`, `DATABASE_URI`, `REDIS_URI`, ...). `LD_PRELOAD` (mimalloc) and `NODE_OPTIONS="--max-semi-space-size=8 --expose-gc"` are preset as upstream does, plus `MIMALLOC_RESET_DELAY=0` and `MIMALLOC_PURGE_DELAY=0` (freed pages go back to the OS at once); the entrypoint is `node` with `/app/packages/server/dist/server.js`.
- Compose healthchecks that use `wget` or a shell do not work here; use an external probe.

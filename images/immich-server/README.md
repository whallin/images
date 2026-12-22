# immich-server

[Immich](https://github.com/immich-app/immich) server 4.0.1 (AGPL-3.0-only): API, workers and web UI, repacked from `ghcr.io/immich-app/immich-server:v4.0.1` (pinned by digest) and published as `ghcr.io/whallin/immich-server`. Pair it with `immich-machine-learning` and `immich-postgres` from this repo.

## Differences from upstream

- **No shell, package manager or coreutils.** A throwaway stage (`prune.sh`) strips docs, locales, headers, static libraries, source maps, type declarations, musl addons and dpkg/apt state, checks the shared-library closure, removes the shell tooling and flattens the result into one layer on `scratch`. Kept: node, ffmpeg/ffprobe, tini, restic, `pg_dump`/`pg_dumpall`/`psql` for each shipped Postgres major, and perl for exiftool.
- **Launchers in Node.** `start.mjs` and `healthcheck.mjs` replace upstream's `start.sh`, `get-cpus.sh` and `immich-healthcheck` with the same behaviour (`*_FILE` secrets, CPU-based `UV_THREADPOOL_SIZE`, mimalloc, `immich-admin`). No `HEALTHCHECK` is declared; probe `GET /api/server/ping` externally.
- **Non-root.** UID/GID 1000 with `/data` owned by it; upstream runs as root.
- **Security updates over the pinned upstream.** Debian packages Trivy flags are upgraded with apt in the throwaway stage, and a few npm packages (multer, undici, ws, engine.io, systeminformation, fast-uri) are replaced by pinned, checksummed same-major releases. Each patch is skipped once upstream ships another version.
- **Legacy GPU stacks dropped.** The pre-Gen12 Intel OpenCL stack (compute-runtime legacy1, IGC 1.x, opencl-clang 14), the i965 and radeonsi VA-API drivers and the Mesa Intel/Radeon Vulkan drivers are removed. Intel QSV/VA-API (iHD) and OpenCL tonemapping on current Intel GPUs (compute-runtime, IGC 2) are kept; so is NVIDIA support.
- **Accepted findings.** `.trivyignore` lists CVEs in the bundled `tar` (node-gyp only, never imported) and in the FUTO `restic` and `restic-proxy` binaries (prebuilt upstream, cannot be rebuilt here). Re-check them when upstream bumps those images.

## Running it

```yaml
services:
  immich-server:
    image: ghcr.io/whallin/immich-server:4.0.1-r1
    user: "1000:1000"
    volumes:
      - /path/to/upload:/data     # must be writable by 1000
    environment:
      DB_HOSTNAME: database
      REDIS_HOSTNAME: redis
    ports: ["2283:2283"]
```

Database, Redis and machine-learning settings are the same as upstream's.

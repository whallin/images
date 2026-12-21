# ontime

[Ontime](https://github.com/cpvalente/ontime) 4.16.1 (GPL-3.0-or-later), built from the tagged source release with upstream's `pnpm build:docker`. No source patches; differences are in the base image and runtime only. Compared against `getontime/ontime:v4.16.1`.

## Differences from upstream

- **Distroless Node 24 (`nonroot`) instead of `node:alpine`.** No shell, package manager or `curl` (`docker exec` into a shell is unavailable).
- **Non-root.** UID/GID `65532`; upstream runs as root. Port `4001` is unprivileged.
- **Checksummed source archive** of the release tag, source maps removed.

Same layout as upstream otherwise: `NODE_ENV=docker`, `ONTIME_DATA=/data/`, ports `4001/tcp` (HTTP and WebSocket at `/ws`), `8888/udp` (OSC in) and `9999/udp` (OSC out).

## Running it

```yaml
services:
  ontime:
    image: ghcr.io/whallin/ontime:4.16.1-r1
    user: "65532:65532"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["4001:4001/tcp", "8888:8888/udp", "9999:9999/udp"]
    volumes:
      - /mnt/user/appdata/ontime:/data
    environment:
      TZ: Europe/Copenhagen
      SESSION_PASSWORD: change-me   # optional, see below
```

- No `tmpfs` is needed: everything writable lives under `/data` (projects, uploads, logs, custom styles).
- Chown existing data once, because upstream ran as root: `chown -R 65532:65532 /mnt/user/appdata/ontime`.
- `SESSION_PASSWORD` is Ontime's only built-in protection: one shared password for every page, the API and the WebSocket. Leave it unset only on a trusted network.
- Health check externally with `GET /ready` (public, no password).

## Security exceptions

None (no `.trivyignore`).

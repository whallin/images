# beszel-agent

[Beszel](https://github.com/henrygd/beszel) agent 0.21.2 (MIT), built from the release source tarball and published as `ghcr.io/whallin/beszel-agent`. Replaces `henrygd/beszel-agent:0.21.2`; no source patches. The hub is `ghcr.io/whallin/beszel`.

## Differences from upstream

- **`gcr.io/distroless/static-debian13` instead of `scratch`.** Adds `/tmp` and zone data; no shell, package manager or `curl`.
- **Non-root.** UID/GID 65532 (upstream runs as root). `/var/lib/beszel-agent` is owned by it.
- **No `smartctl`.** SMART disk data is unavailable; use upstream's `-alpine` agent image or a host install if you need it.
- **Without the AMD GPU name table** (`/usr/share/libdrm/amdgpu.ids`); CGO off and no glibc/NVML build, as upstream's default image. `linux/amd64` only.
- **Gate: `report`.** Upstream's `scratch` image is smaller, because ours adds distroless's `/tmp`, zone data and non-root user.
- **Same runtime as upstream:** entrypoint `/agent`, configuration through environment variables (`KEY`, `PORT`, `EXTRA_FILESYSTEMS`, ...).

## Running it

```yaml
services:
  beszel-agent:
    image: ghcr.io/whallin/beszel-agent:0.21.2-r1
    user: "65532:65532"
    group_add: ["281"]            # GID owning /var/run/docker.sock on the host
    network_mode: host
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    environment:
      KEY: "ssh-ed25519 AAAA..."   # the hub's public key
      PORT: "45876"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - /mnt/cache:/extra-filesystems/cache:ro
```

- A `:ro` socket mount does not make the Docker API read-only; put a socket proxy in front if that matters.
- Mount extra disks under `/extra-filesystems/<name>` to have them reported alongside the root filesystem.
- Without `KEY` (or `KEY_FILE`) the agent exits at start.

## Security exceptions

None (no `.trivyignore`).

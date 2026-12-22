# cloudflared

Cloudflare Tunnel client built from the release source tarball on `scratch`. Upstream: `cloudflare/cloudflared:2026.12.2`
(distroless `base-debian13:nonroot`, UID 65532, `ENTRYPOINT ["cloudflared"]`, `CMD ["version"]`, `NO_AUTOUPDATE=true`).

## Changes vs upstream

- `scratch` instead of `base-debian13`: the binary is static (`CGO_ENABLED=0`), so glibc and the Debian base files are dead weight.
  Only CA certificates, the Go toolchain's `zoneinfo.zip` (`ZONEINFO`) and a `nonroot` passwd/group entry are copied in.
- Built as upstream's container build does: `main.Version`, `main.BuildTime` (from `RELEASE_NOTES` mtime), `metrics.Runtime=virtual`
  (metrics bind 0.0.0.0), `GOFIPS140=off`, and upstream's Go 1.27.5 `crypto/tls` patch (issue 1827) applied to the builder toolchain.
- `-trimpath -buildid=` for reproducibility. Symbols kept (`-w` only, no `-s`) for eBPF profiling, as the repo standard requires;
  stripping `-s` would save about 1 MiB and was rejected for that reason. `GOAMD64=v2` (runs on CPUs without AVX2, such as the Celeron J4125). UPX not used.
- Same entrypoint, command, user, `NO_AUTOUPDATE=true` and binary path (`/usr/local/bin/cloudflared`) as upstream.
- Renovate bumps `version`; the `ADD --checksum` in the Dockerfile (source tarball sha256) and the Go patch name must be updated with it.

## Results

From CI (oneshot `version`, so idle memory is not measured). Gate: enforce, better on size and ready time.

| | Size (MiB) | Ready (s) |
| --- | ---: | ---: |
| ours | 30.2 | 0.16 |
| `cloudflare/cloudflared:2026.12.2` | 62.0 | 0.17 |

The ready-time gap is noise; the win is size. Not verified: a real tunnel connection to Cloudflare's edge (CI has no token).

## Running it

```yaml
services:
  cloudflared:
    image: ghcr.io/whallin/cloudflared:2026.12.2-r1
    command: tunnel --no-autoupdate run
    environment:
      TUNNEL_TOKEN: ${TUNNEL_TOKEN}
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    network_mode: host   # common; or put it on the network of the services it fronts
    restart: unless-stopped
```

No volume, tmpfs or chown is needed: the runtime user is 65532:65532, same as upstream, and cloudflared writes nothing to disk in
token mode. Upstream paths and UID are identical, so migration is an image swap.

# adguardhome

AdGuard Home built from the tagged source (with the release's prebuilt frontend, checksum pinned) on `gcr.io/distroless/static-debian13`, because the release binary carries Go 1.27.4 and x/net 0.63.0 with fixable HIGH CVEs (rebuilt with Go 1.27.5 and x/net 0.64.0). Compared against `adguard/adguardhome:v<version>` (Alpine).

## Changed vs upstream

- Base: distroless static instead of Alpine. No shell, no package manager, no entrypoint script. The binary is the entrypoint with upstream's arguments (`--no-check-update -c /opt/adguardhome/conf/AdGuardHome.yaml -w /opt/adguardhome/work -h 0.0.0.0`).
- Runs as `65532:65532`. Upstream runs as root.
- Port 53 without root and without sysctl: `cap_net_bind_service=+ep` is set as a file capability on the binary in the build stage. It survives the stage-to-stage `COPY` (the binary is copied without `--chown`, which would clear it); `test/smoke.sh` proves it by serving DNS on :53 as uid 65532 with `--read-only --cap-drop ALL --cap-add NET_BIND_SERVICE`.
- Same paths as upstream: `/opt/adguardhome/work` and `/opt/adguardhome/conf`, both owned by 65532 in the image.

## Left out

Alpine and its packages, the entrypoint shell script, upstream's root user. Nothing in AdGuard Home itself is changed or patched.

## Measured (CI)

See the `measurements adguardhome` group in the CI run: MEASUREMENTS_PLACEHOLDER

## Gate

`enforce`.

## Running it

```yaml
services:
  adguardhome:
    image: ghcr.io/whallin/adguardhome:1.0.2-r1
    network_mode: host          # or publish 53/tcp, 53/udp, 3000, 80, 443, 853, 5443
    read_only: true
    user: "65532:65532"         # the image default
    cap_drop: [ALL]
    cap_add: [NET_BIND_SERVICE] # required for :53 (and :80/:443/:853); see below
    # do NOT set security_opt: no-new-privileges:true
    volumes:
      - ./conf:/opt/adguardhome/conf
      - ./work:/opt/adguardhome/work
```

`read_only: true` needs no tmpfs: AdGuard Home only writes to the conf and work volumes (a tmpfs on `/opt/adguardhome/work` with `uid=65532` works for a stateless run).

### Failure modes

- File capabilities are only applied when the capability is in the container's bounding set. With `cap_drop: [ALL]` and no `cap_add: [NET_BIND_SERVICE]` the kernel refuses to exec the binary (`operation not permitted`) and the container does not start.
- `no-new-privileges` blocks file capabilities, so the process would start without the capability and fail to bind :53 (`permission denied`). Do not set it.
- With the capability the process can bind any port; ports above 1023 (the web wizard on 3000) need nothing.

### Migrating from `adguard/adguardhome`

Upstream runs as root (uid 0) with the same `/opt/adguardhome/work` and `/opt/adguardhome/conf` paths, so existing volumes map 1:1, but they must be handed to the new user once:

```sh
chown -R 65532:65532 ./conf ./work
```

DHCP server mode is untested here and likely needs more than `NET_BIND_SERVICE` (raw sockets); it is not covered.

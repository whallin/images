# haproxy

HAProxy 3.4.10 built from the official source tarball on `gcr.io/distroless/cc-debian13`. Replaces
`haproxytech/haproxy:alpine-s6-3.4` (Alpine, s6-overlay, Data Plane API, AWS-LC, Lua, jemalloc).

## Changes from upstream (`haproxytech/haproxy`, alpine-s6)

- Built like docker-library/haproxy: `TARGET=linux-glibc`, OpenSSL (the base's libssl3, 3.5 series), PCRE2
  with JIT, Prometheus exporter (`USE_PROMEX`), `getaddrinfo`, pthread emulation. Symbols kept, frame
  pointers on.
- Runs as uid/gid 99 directly: no shell, no entrypoint script, no s6, no package manager.
- `-W -db -f /usr/local/etc/haproxy/haproxy.cfg` is the default command: master-worker mode in the
  foreground. The config path is the same as upstream's (`/usr/local/etc/haproxy/haproxy.cfg`).
- `STOPSIGNAL SIGUSR1`: `docker stop` is a graceful stop (workers finish open connections).
- A tiny default config (`:8080`, answers `200 ok`) is baked in so the image starts without a mount.
  Mount your own file over it.

Left out: Data Plane API and s6 (see below), Lua, QUIC/HTTP3, AWS-LC (OpenSSL instead), jemalloc,
`/usr/local/etc/haproxy/errors`, socat, shell.

## Reload and Data Plane API

The s6 image supervises haproxy and the Data Plane API, and the API reloads haproxy through s6. This
image has neither. It runs `haproxy -W` directly, and the master process reloads on `SIGUSR2`:

```sh
docker kill -s USR2 haproxy      # re-reads the config; a config error keeps the old workers serving
```

(Compose: `docker compose kill -s USR2 haproxy`.) The container does not restart. The master re-executes
itself with the same arguments, so the config path is fixed by `command`. Anything that used the Data
Plane API (port 5555, runtime config edits from the API) does not work; edit the file and send `USR2`.
A runtime socket still works if your config declares one (`stats socket`) in a writable directory.

## Differences that can break a config

- Not root. Config lines that need root fail: `user haproxy`/`group haproxy`, `chroot`, `setcap`-style
  low ports (<1024; use `net.ipv4.ip_unprivileged_port_start=0` as a sysctl or bind high ports).
  Remove `user`/`group`/`chroot` from `global`.
- Certificate and map files referenced by the config must be readable by uid 99.
- No Lua (`lua-load`, `lua-prepend-path`) and no `quic`/`h3` binds: such configs are rejected at start.
- `log stdout format raw local0` works; `log /dev/log` does not (no syslog socket).
- The upstream `/start.sh` features (`HAPROXY_*` env, s6 `services.d`, Data Plane API env) are gone.

## Measured (CI, vs `haproxytech/haproxy:alpine-s6-3.4.10`)

MEASUREMENTS_PLACEHOLDER

## Running it

```yaml
services:
  haproxy:
    image: ghcr.io/whallin/haproxy:3.4.10-r1
    user: "99:99"                  # the default; upstream ran as root and dropped to its haproxy user
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    sysctls:
      net.ipv4.ip_unprivileged_port_start: 0   # only if you bind :80/:443 inside the container
    volumes:
      - ./haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro   # same path as upstream; readable by 99
      # - ./certs:/usr/local/etc/haproxy/certs:ro
    ports: ["80:80", "443:443"]
    restart: always
```

No `tmpfs` is needed unless your config writes (a `stats socket` or `server-state-file`): mount a
`tmpfs` such as `/run/haproxy:uid=99,gid=99` and point the config at it. No `cap_add` is needed. Drop the
`5555` port and any `/etc/s6-overlay`, `dataplaneapi` volumes. Reload with
`docker kill -s USR2 haproxy`; check a config with
`docker run --rm -v ./haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro ghcr.io/whallin/haproxy:3.4.10-r1 -c -f /usr/local/etc/haproxy/haproxy.cfg`.

# valkey

Valkey 9.2.2 built from the official source tarball on `gcr.io/distroless/cc-debian13`. Immich's latest
release (v3.4.3) pins `docker.io/valkey/valkey:9@sha256:...` in its compose file; this image tracks the
same major (9) at the latest stable release.

## Changes from upstream (`valkey/valkey`, Debian)

- Same build as valkey-io/valkey-container: `BUILD_TLS=yes`, static zstd, fast_float, bundled jemalloc
  (configured as Debian does), protected mode off by default (patched in `config.c`, so it holds
  without a config file), Lua built in. TLS uses the base's libssl3 (same OpenSSL 3.5 series as the build stage).
- Symbols kept (`strip --strip-debug`), frame pointers on. Built with `-march=x86-64-v3` (needs AVX2).
- Runs as uid/gid 999 directly. No `docker-entrypoint.sh`, so no chown of `/data` and no privilege drop.
- `/data` is created in the image owned by 999:999, so a new named volume or anonymous volume inherits that.
- Default command and defaults are upstream's: `valkey-server` with no config file (RDB snapshots on the
  built-in `save` schedule, no AOF), port 6379, `/data`.

Left out: valkey-benchmark, valkey-check-rdb/aof, valkey-sentinel, systemd notify support, shell, gosu,
tini, tzdata. `redis-cli` is kept as a symlink to `valkey-cli`.

Behaviour differences to know about:

- No entrypoint script: `command: ["--appendonly", "yes"]` (flags only) does not work. Write
  `command: ["valkey-server", "--appendonly", "yes"]`.
- No shell: a healthcheck such as `redis-cli ping | grep -q PONG || exit 1` fails. Use an exec form
  (below).
- No tini as PID 1; valkey handles SIGTERM itself (it saves, then exits) and spawns no child processes
  other than its own fork for background saves.

## Measured (CI, vs `valkey/valkey:9.2.2`)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 37.1 | 5.11 | 3.8 |
| upstream | 123.2 | 5.13 | 4.0 |

Gate: `enforce`, better on all three. Ready time is the 5 s settle window of the generic check (the
image has no HTTP port), so it is not a meaningful difference; the real wins are size (-70%) and a
slightly lower idle memory.

## Running it

```yaml
services:
  redis:
    image: ghcr.io/whallin/valkey:9.2.2-r1
    user: "999:999"            # the default; upstream's image also used 999 (valkey) after dropping from root
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    tmpfs:
      - /tmp:uid=999,gid=999   # not required by valkey itself; only if you use it
    volumes:
      - valkey-data:/data      # must be writable by 999:999
    healthcheck:
      test: ["CMD", "valkey-cli", "ping"]   # no shell: exec form, exit code is 0 only on a reply
    restart: always
volumes:
  valkey-data:
```

- `/data` (upstream: `/data`, owned by valkey 999:999; upstream chowned it at start as root). Here nothing
  chowns it. A new named volume copies the image's 999:999 ownership; an existing volume or bind mount
  written by the upstream image is already 999:999. For a fresh bind mount: `chown 999:999 <dir>` on the host.
- No `cap_add` needed; the process never changes user.
- `valkey-cli ping` prints `PONG` and exits 0; with a password set use `valkey-cli -a ... ping` (or
  `REDISCLI_AUTH`/`VALKEYCLI_AUTH`). An error reply (for example NOAUTH) still exits 0 with a message, so
  a stricter check needs to compare output, which needs a shell this image does not have.
- Env vars from the upstream image: none are read by the entrypoint (it has none). Config is by command
  line or a mounted file passed to `valkey-server /path/valkey.conf`.
- Immich: the app needs only `REDIS_HOSTNAME` to point at this service; migration from the upstream image
  keeps the same volume.

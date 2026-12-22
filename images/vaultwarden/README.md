# vaultwarden

[Vaultwarden](https://github.com/dani-garcia/vaultwarden) 1.38.0 (AGPL-3.0-only), built from source with web vault `v2026.11.5`. No source patches; differences are in the build and runtime only. Compared against `vaultwarden/server:1.38.0-alpine`.

## Differences from upstream

- **SQLite only.** Built with `--features sqlite,enable_mimalloc`, without the MySQL and PostgreSQL client libraries. An upstream deployment on MySQL/PostgreSQL cannot use this image.
- **Single static musl binary on `scratch`.** No shell, package manager, `curl` or libc (`docker exec` into a shell is unavailable).
- **`mimalloc` allocator** for lower idle memory than musl's default allocator.
- **Profiling-ready release build.** Upstream's release profile (`opt-level 3`, fat LTO, one codegen unit) with frame pointers and symbols kept, built with `target-cpu=x86-64-v3` (needs AVX2).
- **Web vault without source maps** (`*.map` removed, about half its size).
- **Non-root on port 8080.** UID/GID `1000`, `ROCKET_PORT=8080`. `linux/amd64` only.

## Left out

MySQL/PostgreSQL support, the `s6`/`start.sh`-style wrappers and `curl` used by upstream's `HEALTHCHECK` (probe `GET /alive` from outside), and the Alpine userland.

## Upstream image, for migration

`vaultwarden/server:<version>-alpine` (also `ghcr.io/dani-garcia/vaultwarden:latest-alpine`) runs as root (UID 0) by default, listens on port 80, keeps data in `/data` (`db.sqlite3`, `rsa_key*`, `attachments/`, `sends/`, `icon_cache/`, `config.json`) and has its web vault in `/web-vault`. The data layout is identical here; only ownership and the port change.

## Running it

```yaml
services:
  vaultwarden:
    image: ghcr.io/whallin/vaultwarden:1.38.0-r1
    user: "1000:1000"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["8080:8080"]          # container port is 8080, not 80
    volumes:
      - /mnt/user/appdata/vaultwarden:/data
    environment:
      DOMAIN: https://vault.example.com
```

- No `tmpfs` is needed: everything writable lives under `/data` (the icon cache and attachments included).
- `cap_drop: [ALL]` needs no `cap_add` (port 8080 is unprivileged).
- Chown the existing data once, because upstream ran as root: `chown -R 1000:1000 /mnt/user/appdata/vaultwarden` (on Unraid, host path as mapped to `/data`).
- Keep `DATABASE_URL` unset or a SQLite path; any other environment variable works as upstream. Set `ROCKET_PORT=80` plus `cap_add: [NET_BIND_SERVICE]` only if you must keep port 80.
- Vaultwarden refuses to start without a mounted `/data`, unless `I_REALLY_WANT_VOLATILE_STORAGE=true`.
- Health check externally with `GET /alive`.

## Measured results

CI smoke job, against `vaultwarden/server:1.37.5-alpine`:

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 123.9 | 0.56 | 35.7 |
| upstream | 225.1 | 0.26 | 34.7 |

Gate: `enforce`; wins on size (-45%). Ready time and idle memory are on par with upstream (within noise; upstream's startup is quicker in this run).

## Security exceptions

None (no `.trivyignore`).

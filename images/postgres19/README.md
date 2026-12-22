# postgres19

PostgreSQL 19.0 on Debian `trixie-slim` (glibc), contrib modules only. Upstream: [postgres/postgres](https://github.com/postgres/postgres), compared against `postgres:19.0-alpine`.

This is the PostgreSQL 19 build of [`postgres`](../postgres/README.md) (18). The recipe is identical apart from the major: same Dockerfile, entrypoint, hardening, uid/gid and defaults. It lives in its own directory so `postgres` (18) stays buildable and published as the fallback during a migration; the published image is `ghcr.io/whallin/postgres19`.

## Migrating from `ghcr.io/whallin/postgres` (18)

- Both are glibc on trixie, so there is no collation difference between them. A major upgrade still needs `pg_dumpall`/`pg_dump` and restore into a new cluster, or `pg_upgrade`; the 18 data directory cannot be started by this image.
- The cluster lives in `PGDATA=/var/lib/postgresql/19/docker` below the same `VOLUME /var/lib/postgresql`, so an 18 volume and a 19 volume can be the same host path without colliding. The entrypoint creates a new cluster only if `19/docker` is empty and requires `POSTGRES_PASSWORD` or `POSTGRES_PASSWORD_FILE` then.
- uid/gid, environment variables, entrypoint behaviour and flags are unchanged from the 18 image (uid/gid 999, no `gosu`, `scram-sha-256`, builtin `C.UTF-8`).

## Differences from upstream

- **glibc, not musl.** Debian trixie base, packages from the PostgreSQL project's apt repository (unpacked with `dpkg`, `/var/lib/dpkg/status` kept for scanners). This image ships only the glibc locales `C.UTF-8` and `en_US.UTF-8`.
- **Pruned runtime.** No JIT (`postgresql-19-jit`, LLVM; keep `jit=off`), perl, python, `postgresql-common`, systemd, apt/dpkg tools, setuid files, docs, man pages, translations, bitcode.
- **Custom entrypoint, no `gosu`.** Runs as the postgres user from the start (no root phase), so the data volume must already be owned by it. Initialises a new cluster with `scram-sha-256` and the builtin `C.UTF-8` locale. No `/docker-entrypoint-initdb.d`. Other commands (`psql`, `pg_dump`, ...) run as given.
- **Shell kept, `curl` removed.** `/bin/sh` stays because `archive_command`/`restore_command` and the entrypoint use it.
- **Defaults kept:** `listen_addresses = '*'`, port 5432, `STOPSIGNAL SIGINT`, and the per-major layout `PGDATA=/var/lib/postgresql/19/docker` under `VOLUME /var/lib/postgresql`, as `postgres:19-alpine`.

## Left out

pgBackRest, pgvector and hypopg. Contrib (`pg_stat_statements`, `pgcrypto`, `pg_trgm`, ...) is included.

## Running it

```yaml
services:
  postgres:
    image: ghcr.io/whallin/postgres19:19.0-r1
    user: "999:999"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    tmpfs:
      - /tmp
      - /var/run/postgresql:uid=999,gid=999,mode=2775   # unix socket and postmaster pid lock
    shm_size: 256m
    environment:
      POSTGRES_PASSWORD_FILE: /run/secrets/pg_password   # or POSTGRES_PASSWORD; only used for a new cluster
    volumes:
      - /mnt/user/appdata/postgres19:/var/lib/postgresql   # chown 999:999
```

- Mount the volume at `/var/lib/postgresql` (not `.../data`), or set `PGDATA` to match the mount.
- `POSTGRES_USER`, `POSTGRES_DB`, `POSTGRES_INITDB_ARGS` work as upstream; a new cluster requires a password.
- No `cap_add` needed. Health check externally with `pg_isready`.

## Measured results

Not yet measured; the CI smoke job compares against `postgres:19.0-alpine` (gate `enforce`).

## Security exceptions

None (no `.trivyignore`).

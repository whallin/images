# postgres

PostgreSQL 18.7 on Debian `trixie-slim` (glibc), contrib modules only. Upstream: [postgres/postgres](https://github.com/postgres/postgres), compared against `postgres:18.7-alpine`.

## Read this before reusing an existing Alpine data directory

The deployed `postgres:18-alpine` is built on **musl**, this image on **glibc**. They do not sort text the same way:

- A cluster whose databases use a libc locale such as `en_US.utf8` (the Alpine image's default when initialised with `POSTGRES_INITDB_ARGS` locale settings, or any non-`C` libc locale) orders text by code point on musl but by the locale's rules on glibc. **B-tree indexes on text columns, unique constraints, and range partitions built under musl can be silently wrong under glibc** (missed rows, duplicate keys accepted).
- Check first: `SELECT datname, datlocprovider, datcollate, datctype FROM pg_database;`. If every database is `C`, `C.UTF-8` or provider `b` (builtin), nothing differs and the data directory works as is.
- Otherwise do one of: (a) `pg_dump`/`pg_dumpall` from the Alpine server and restore into a fresh cluster of this image (recommended); or (b) start this image on the old directory and immediately run `REINDEX DATABASE <db>;` (and `REINDEX SYSTEM <db>;`) in every database, then `ALTER DATABASE <db> REFRESH COLLATION VERSION;`. Until the reindex finishes, do not let applications write. Partitioned tables by text range need a dump/restore.
- This image ships only the glibc locales `C.UTF-8` and `en_US.UTF-8`. A cluster using any other locale will not start.

## Differences from upstream

- **glibc, not musl.** Debian trixie base, packages from the PostgreSQL project's apt repository (unpacked with `dpkg`, `/var/lib/dpkg/status` kept for scanners).
- **Pruned runtime.** No JIT (`postgresql-18-jit`, LLVM; keep `jit=off`), perl, python, `postgresql-common`, systemd, apt/dpkg tools, setuid files, docs, man pages, translations, bitcode.
- **Custom entrypoint, no `gosu`.** Runs as the postgres user from the start (no root phase), so the data volume must already be owned by it. Initialises a new cluster with `scram-sha-256` and the builtin `C.UTF-8` locale. No `/docker-entrypoint-initdb.d`. Other commands (`psql`, `pg_dump`, ...) run as given.
- **Shell kept, `curl` removed.** `/bin/sh` stays because `archive_command`/`restore_command` and the entrypoint use it.
- **Defaults kept:** `listen_addresses = '*'`, port 5432, `STOPSIGNAL SIGINT`, and the 18-style layout `PGDATA=/var/lib/postgresql/18/docker` under `VOLUME /var/lib/postgresql`, as `postgres:18-alpine`.

## Left out

pgBackRest, pgvector and hypopg (the original recipe's extras): the deployed upstream image has none of them. Contrib (`pg_stat_statements`, `pgcrypto`, `pg_trgm`, ...) is included. Add the extra packages to the Dockerfile if needed later.

## Upstream image, for migration

`postgres:18-alpine` runs the entrypoint as root, drops to `postgres` with `su-exec`, with **uid/gid 70**; the Debian image uses 999. Data lives at `PGDATA=/var/lib/postgresql/18/docker` (volume `/var/lib/postgresql`); older 17-and-below images used `/var/lib/postgresql/data`.

This image defaults to uid/gid **999**, so chown the volume once: `chown -R 999:999 <host path for /var/lib/postgresql>`. To keep uid 70 instead, build with `--build-arg PG_UID=70` (not what the published image does).

## Running it

```yaml
services:
  postgres:
    image: ghcr.io/whallin/postgres:18.7-r1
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
      - /mnt/user/appdata/postgres:/var/lib/postgresql   # chown 999:999
```

- Mount the volume at `/var/lib/postgresql` (not `.../data`), or set `PGDATA` to match the mount.
- `POSTGRES_USER`, `POSTGRES_DB`, `POSTGRES_INITDB_ARGS` work as upstream; a new cluster requires a password.
- No `cap_add` needed. Health check externally with `pg_isready`.
- Major-version note: this is PostgreSQL 18; cluster files from other majors need `pg_upgrade` or dump/restore.

## Measured results

CI smoke job, against `postgres:18.7-alpine`:

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 136.3 | 15.08 | 28.1 |
| upstream | 301.7 | 15.22 | 28.3 |

Gate: `enforce`; better on all three (size -55%, ready and memory marginally).

## Security exceptions

None (no `.trivyignore`).

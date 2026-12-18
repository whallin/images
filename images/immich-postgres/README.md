# immich-postgres

Drop-in for `ghcr.io/immich-app/postgres:18-vectorchord0.5.3`: PostgreSQL 18, VectorChord 0.5.3 (`vchord`) and pgvector 0.8.7 on a pruned Debian bookworm root. Upstream: [immich-app/base-images](https://github.com/immich-app/base-images) (compared against `ghcr.io/immich-app/postgres:18-vectorchord0.5.3`).

The tag mirrors Immich's `<pg major>-vectorchord<version>` naming. Immich v3.4.3's own compose file still pins `14-vectorchord0.4.3-pgvectors0.2.0` and its `main` branch pins `19-vectorchord1.5.0`; this image is built for the 18/0.5.3 cluster layout (`pgdata18:/var/lib/postgresql`). Bumping the PostgreSQL major or VectorChord needs a data migration and a manual change to `image.yml` (`version` and `build-args`); there is no Renovate comment on purpose.

## Differences from upstream

- **Same base libc.** Upstream is `postgres:18-bookworm` (glibc 2.36); this image is `debian:bookworm-slim` (glibc 2.36), so the `en_US.utf8` libc collation of an existing cluster sorts the same and no REINDEX is needed. (Trixie would have meant glibc 2.41; avoided on purpose.) PostgreSQL itself is 18.x from the PGDG repository (upstream's tag held 18.2 at build time), pgvector is 0.8.7 (upstream 0.8.1; run `ALTER EXTENSION vector UPDATE;` if you want the new SQL objects, not required to run).
- **No gosu, no root.** Runs as `USER 999:999` (the same UID/GID as the official image). The entrypoint cannot chown: the data volume must already belong to 999:999. A fresh named volume inherits it from the image.
- **Left out:** gosu, JIT (`postgresql-18-jit`, LLVM bitcode), perl, python, `postgresql-common`, systemd, `apt`/`dpkg` tools, docs, man pages, translations, setuid bits, and every locale except `C.utf8` and `en_US.utf8`. PostgreSQL's JIT is simply unavailable (queries run without it). Not in the image: pgvecto.rs (`vectors.so`), `HEALTHCHECK`, `/docker-entrypoint-initdb.d`, `major-upgrade.sh`, and upstream's check that refuses NFS/SMB for `PGDATA` (`IGNORE_DATABASE_FSTYPE`): keep the data on local storage.
- **Kept from upstream:** the entrypoint behaviour (`POSTGRES_USER/PASSWORD/DB`, `DB_USERNAME/DB_PASSWORD/DB_DATABASE_NAME` fallbacks, all `*_FILE` variants, `POSTGRES_INITDB_ARGS`), `DB_STORAGE_TYPE=SSD|HDD` with the same tuning files (`shared_preload_libraries = 'vchord.so'`, `search_path = '"$user", public'`, `shared_buffers = 512MB`, ...), `PGDATA=/var/lib/postgresql/18/docker`, `VOLUME /var/lib/postgresql`, the `data/18` layout fallbacks, the default `CMD postgres -c config_file=/etc/postgresql/postgresql.conf`, `LANG=en_US.utf8`, `STOPSIGNAL SIGINT`, port 5432.
- **Config location.** Upstream copies the tuning file to `/etc/postgresql/postgresql.conf` at start (so it needs a writable `/etc/postgresql`). Here that path is a symlink to `/var/run/postgresql/postgresql.conf`, written at start unless it exists, so only the socket directory needs to be writable. Use `-c` flags, `$PGDATA/postgresql.conf` or `postgresql.override.conf` for custom settings; bind-mounting a file over `/etc/postgresql/postgresql.conf` will not work as with upstream (mount it at `/etc/postgresql/postgresql.override.conf` instead).
- **Reproducible build.** Base pinned by digest, VectorChord's `.deb` fetched with `ADD --checksum`, PGDG key pinned by fingerprint, final stage one copy of the root filesystem. PGDG packages themselves are the newest in the repository at build time.

## Measured (CI, PR #8)

| | Size (MiB) | Ready (s)* | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 143.8 | 15.08 | 49.0 |
| `ghcr.io/immich-app/postgres:18-vectorchord0.5.3` | 433.7 | 15.46 | 49.5 |

\* No port to probe, so "ready" is the 15 s `smoke.settle`; it carries no information. Size is the real win (about 3x smaller); memory is equal within noise.

Gate: `enforce`, better on size (and nominally on the other two). `test/smoke.sh` additionally checks `shared_preload_libraries`, `CREATE EXTENSION vchord CASCADE`, a `vchordrq` index with a nearest-neighbour query, `cube`/`earthdistance`/`pg_trgm`/`unaccent`, `data_checksums`, the `en_US.utf8` collation, time zones, restart on existing data, and a `--read-only`, `--cap-drop ALL` run on the same volume.

## Running it

Replace `ghcr.io/immich-app/postgres:18-vectorchord0.5.3` with the image below; keep the volume and environment as they are.

```yaml
database:
  image: ghcr.io/whallin/immich-postgres:18-vectorchord0.5.3-r1
  user: "999:999"              # the default; the volume must be owned by 999:999
  read_only: true
  tmpfs:
    - /run/postgresql:uid=999,gid=999,mode=3777
    - /tmp
  cap_drop: [ALL]
  security_opt: ["no-new-privileges:true"]
  shm_size: 128mb
  environment:
    POSTGRES_USER: ${DB_USERNAME}
    POSTGRES_PASSWORD: ${DB_PASSWORD}
    POSTGRES_DB: ${DB_DATABASE_NAME}
    POSTGRES_INITDB_ARGS: --data-checksums   # only used when the cluster is created
    # DB_STORAGE_TYPE: HDD                    # SSD (default) or HDD tuning
  volumes:
    - ${DB_DATA_LOCATION}:/var/lib/postgresql   # same as upstream: cluster in 18/docker
```

- **No `cap_add` needed.** The server never changes user or ownership.
- **Existing volume:** upstream also ran PostgreSQL as UID 999, so an existing data directory normally already fits. Verify with `ls -ln` that the cluster is owned by 999; otherwise `chown -R 999:999` it once from the host before starting.
- **Command:** Immich's compose may pass extra `-c` flags in `command`; keep them, starting with `postgres -c config_file=/etc/postgresql/postgresql.conf`. `shared_preload_libraries` is already set by that config; if you override it in `command`, keep `vchord.so`.
- **Health check:** none built in (upstream's script is not shipped). Use `pg_isready -U postgres -d immich` from the orchestrator.
- Immich creates its extensions itself on start (`CREATE EXTENSION vchord`, `vector`, `cube`, `earthdistance`).

## Unverified

Not tested against a real Immich server or an upstream-created cluster; only against a fresh cluster created by this image in CI.

## Security exceptions

None (no `.trivyignore`).

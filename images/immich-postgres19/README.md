# immich-postgres19

PostgreSQL 19, VectorChord 1.5.0 (`vchord`) and pgvector 1.0.0 for Immich on a pruned Debian trixie root. Drop-in for `ghcr.io/immich-app/postgres:19-vectorchord1.5.0` (what Immich's `main` branch pins), but only for a **new PostgreSQL 19 cluster**: restore a dump into it, do not point it at an 18 data directory. Upstream: [immich-app/base-images](https://github.com/immich-app/base-images), compared against `ghcr.io/immich-app/postgres:19-vectorchord1.5.0`.

This is the PostgreSQL 19 variant of [`immich-postgres`](../immich-postgres/README.md) (18, VectorChord 0.5.3). That one stays buildable and published as the rollback. The published image is `ghcr.io/whallin/immich-postgres19`; the tag mirrors Immich's `<pg major>-vectorchord<version>` naming. `image.yml` has no Renovate comment on purpose: a major or VectorChord bump needs a data migration.

## Differences from the 18 image

- **Debian trixie, not bookworm.** The 18 image keeps bookworm (glibc 2.36) so existing `en_US.utf8` clusters sort the same. A PostgreSQL 19 cluster is created by dump/restore (indexes are rebuilt), so that constraint does not apply; trixie (glibc 2.41) matches upstream's pgvector base and the `postgres19` image.
- **VectorChord from `pgsty/vchord`**, `postgresql-19-vchord_1.5.0-1_amd64.deb`, `ADD --checksum` pinned (sha256 `ae2c4087...edf9e`, equal to the release's `.sha256` file). The 1.5.0 release carries the PostgreSQL 19 packages; tensorchord/VectorChord does not.
- **pgvector 1.0.0** from the PostgreSQL apt repository (`postgresql-19-pgvector=1.0.0-*`); upstream's tag still has 0.8.7. See the upgrade notes below, 1.0 changes defaults.
- Everything else is unchanged from the 18 image: uid/gid `999:999`, no `gosu`, `PGDATA=/var/lib/postgresql/19/docker` under `VOLUME /var/lib/postgresql`, `LANG=en_US.utf8`, `DB_STORAGE_TYPE=SSD|HDD`, the same entrypoint env (`POSTGRES_*`, `DB_*`, all `*_FILE`), `POSTGRES_INITDB_ARGS`, config at `/etc/postgresql/postgresql.conf` linked into `/var/run/postgresql`, `STOPSIGNAL SIGINT`, port 5432. Left out as before: gosu, JIT, perl, python, `postgresql-common`, systemd, apt/dpkg tools, docs, setuid bits, other locales, pgvecto.rs, `HEALTHCHECK`, `/docker-entrypoint-initdb.d`, `major-upgrade.sh`, the NFS/SMB check.

## Migrating an Immich database from the 18 image

Dump from the running 18 server, restore into an empty PostgreSQL 19 cluster. `pg_dump` does not pin extension versions: the restore runs `CREATE EXTENSION` at the new defaults (vchord 1.5.0, vector 1.0.0) and rebuilds every index while loading, so no `ALTER EXTENSION ... UPDATE` is needed after it.

1. Stop Immich. Take the dump with the 18 image's tools, e.g. `pg_dumpall --clean --if-exists --username=<user> > dump.sql` (Immich's documented way).
2. Start this image on an empty volume (`POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB` as before, `POSTGRES_INITDB_ARGS: --data-checksums`) and restore with `psql -U <user> -d postgres -f dump.sql`. Expect the `vchordrq` index builds to take a while.
3. Check in the Immich database:
   ```sql
   SELECT extname, extversion FROM pg_extension WHERE extname IN ('vchord', 'vector');  -- 1.5.0, 1.0.0
   ALTER EXTENSION vchord UPDATE;   -- no-op after a restore; only for a database that kept an older extension
   ALTER EXTENSION vector UPDATE;
   ```
4. pgvector 1.0 changes defaults: HNSW iterative scans are on, IVFFlat `probes` defaults to `sqrt(lists)`, indexes use async I/O (`SHOW effective_io_concurrency`). Immich's vector search uses `vchordrq`, not HNSW/IVFFlat, so this matters only for other queries on the database. To restore the old behaviour: `ALTER DATABASE <db> SET hnsw.iterative_scan = off;` and `ALTER DATABASE <db> SET ivfflat.probes = 1;`.
5. VectorChord 1.5.0 reads 1.4.0 indexes in place and has the same SQL objects and on-disk format. If an index comes from a database that kept an old index (not the case after a restore) and lost graph regions to an older VACUUM, `REINDEX INDEX CONCURRENTLY <index>;`. Cosine indexes built by 1.2.0 or earlier with zero-norm vectors, and `halfvec` indexes built on fp16 CPUs, are also worth a `REINDEX`; a restore already rebuilds them.
6. Run `ANALYZE;`, start Immich, and let it run its own checks (it creates `vchord`, `vector`, `cube`, `earthdistance` itself).

Rollback: keep the 18 volume and the `immich-postgres` image untouched until the 19 database has been verified.

## Running it

```yaml
database:
  image: ghcr.io/whallin/immich-postgres19:19-vectorchord1.5.0-r1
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
    - ${DB_DATA_LOCATION}19:/var/lib/postgresql   # a new, empty directory owned by 999:999
```

A new cluster is not created next to an existing one: the entrypoint refuses when it finds a cluster of another major below `/var/lib/postgresql`, so use a separate host directory for 19.

## Unverified

Not tested against a real Immich server or a restored upstream cluster; only against a fresh cluster created by this image in CI. VectorChord's 1.5.0 notes say PostgreSQL 15 to 19 are supported on x86_64 and aarch64; this image is `linux/amd64` only.

## Security exceptions

None (no `.trivyignore`).

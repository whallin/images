#!/usr/bin/env bash
# Starts the image on an empty volume the way Immich does (POSTGRES_INITDB_ARGS, default command),
# waits for pg_isready, loads vchord (shared_preload_libraries), builds a vchordrq index and runs a
# nearest-neighbour query, checks the locale and the stripped parts, then restarts it on the same
# data with a read-only root filesystem. Gets IMAGE_REF.
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}" c="smoke-immich-postgres-test" v="smoke-immich-postgres-data"
trap 'docker rm -f "$c" &> /dev/null || :; docker volume rm -f "$v" &> /dev/null || :' EXIT

ready() {
  local t0=$SECONDS
  until docker exec "$c" pg_isready -q -h /var/run/postgresql -d immich; do
    if [[ "$(docker inspect -f '{{.State.Running}}' "$c")" != true ]] || ((SECONDS - t0 > 90)); then
      docker logs "$c" >&2; echo "postgres not ready" >&2; exit 1
    fi
    sleep 0.2
  done
}
q() { docker exec "$c" psql -qAt -v ON_ERROR_STOP=1 -U postgres -d immich -c "$1"; }
# expect <value> <sql>: an assignment first, so a failing query stops the script.
expect() { local got; got="$(q "$2")"; [[ $got == "$1" ]] || { echo "'$2' gave '$got', want '$1'" >&2; exit 1; }; }

docker volume create "$v" > /dev/null
docker run -d --name "$c" -v "$v:/var/lib/postgresql" -e POSTGRES_PASSWORD=smoke -e POSTGRES_DB=immich \
  -e POSTGRES_INITDB_ARGS=--data-checksums "$ref" > /dev/null
ready

expect vchord.so "SHOW shared_preload_libraries"
expect '"$user", public' "SHOW search_path"
expect on "SHOW data_checksums"
expect 19 "SELECT current_setting('server_version_num')::int / 10000"
expect en_US.utf8 "SELECT datcollate FROM pg_database WHERE datname = 'immich'"
q "CREATE EXTENSION vchord CASCADE;" > /dev/null
expect 2 "SELECT count(*) FROM pg_extension WHERE extname IN ('vchord','vector')"
expect 1.5.0 "SELECT extversion FROM pg_extension WHERE extname = 'vchord'"
expect 1.0.0 "SELECT extversion FROM pg_extension WHERE extname = 'vector'"
q "CREATE EXTENSION cube; CREATE EXTENSION earthdistance; CREATE EXTENSION pg_trgm; CREATE EXTENSION unaccent;" > /dev/null
q "CREATE TABLE items (id int PRIMARY KEY, embedding vector(3));
   INSERT INTO items SELECT g, ARRAY[g, g * 2, g * 3]::real[]::vector FROM generate_series(1, 300) g;
   CREATE INDEX ON items USING vchordrq (embedding vector_l2_ops);" > /dev/null
expect 7 "SELECT id FROM items ORDER BY embedding <-> '[7,14,21]' LIMIT 1"
# Zone names resolve (tzdata is in the base).
expect 12:00 "SELECT to_char('2026-01-01 11:00+00'::timestamptz AT TIME ZONE 'Europe/Stockholm', 'HH24:MI')"
# Login over TCP with the password (scram), not only the trusted socket.
docker exec -e PGPASSWORD=smoke "$c" psql -qAt -h 127.0.0.1 -U postgres -d immich -c 'SELECT 1' > /dev/null
docker exec "$c" sh -c '! test -e /usr/lib/postgresql/19/lib/llvmjit.so && ! command -v perl && ! command -v apt-get && ! command -v gosu && test "$(id -u)" = 999'

# Restarts on its existing data directory without initdb.
docker restart "$c" > /dev/null
ready
expect 300 "SELECT count(*) FROM items"
docker rm -f "$c" > /dev/null

# Read-only root filesystem: only the socket directory and /tmp are writable besides the volume.
docker run -d --name "$c" --read-only --tmpfs /run/postgresql:uid=999,gid=999,mode=3777 --tmpfs /tmp \
  --cap-drop ALL --security-opt no-new-privileges -v "$v:/var/lib/postgresql" -e POSTGRES_PASSWORD=smoke \
  -e POSTGRES_DB=immich "$ref" > /dev/null
ready
expect 300 "SELECT count(*) FROM items"
expect 7 "SELECT id FROM items ORDER BY embedding <-> '[7,14,21]' LIMIT 1"
echo "immich-postgres smoke ok"

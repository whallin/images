#!/usr/bin/env bash
# Helper for scripts/smoke.sh and test/smoke.sh: Documenso needs PostgreSQL. smoke_up starts a digest-pinned
# postgres on a fresh network, sets SMOKE_NETWORK and adds NEXT_PRIVATE_DATABASE_URL to env_args; smoke_down
# removes it. Names are per process.
smoke_pg_image="postgres:18-alpine@sha256:8b91ad9fee480dd9c050dd82285299bd6922db2a7cf19afb00fdb936ec561ce5"
smoke_up() {
  SMOKE_NETWORK="smoke-documenso-net-$$"
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name "smoke-documenso-db-$$" --network "$SMOKE_NETWORK" --network-alias db \
    -e POSTGRES_USER=documenso -e POSTGRES_PASSWORD=smoke -e POSTGRES_DB=documenso "$smoke_pg_image" > /dev/null
  local _
  # pg_isready can answer during the init-time restart; require a real query on the final server.
  for _ in $(seq 1 60); do
    docker exec "smoke-documenso-db-$$" psql -qtA -U documenso -d documenso -c 'select 1' &> /dev/null && break
    sleep 1
  done
  env_args+=(-e "NEXT_PRIVATE_DATABASE_URL=postgres://documenso:smoke@db:5432/documenso")
}
smoke_down() {
  docker rm -f "smoke-documenso-db-$$" &> /dev/null || :
  docker network rm "${SMOKE_NETWORK:-smoke-documenso-net-$$}" &> /dev/null || :
}

#!/usr/bin/env bash
# Helper for scripts/smoke.sh and test/smoke.sh: Miniflux needs PostgreSQL. smoke_up starts a digest-pinned
# postgres (with a password) on a fresh network, sets SMOKE_NETWORK and adds DATABASE_URL and RUN_MIGRATIONS
# to env_args; smoke_down removes it. Names are per process.
smoke_pg_image="postgres:17-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325"
smoke_up() {
  SMOKE_NETWORK="smoke-miniflux-net-$$"
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name "smoke-miniflux-db-$$" --network "$SMOKE_NETWORK" --network-alias db \
    -e POSTGRES_USER=miniflux -e POSTGRES_PASSWORD=smoke -e POSTGRES_DB=miniflux "$smoke_pg_image" > /dev/null
  local _
  # pg_isready can answer during the init-time restart; require a real query on the final server.
  for _ in $(seq 1 60); do
    docker exec "smoke-miniflux-db-$$" psql -qtA -U miniflux -d miniflux -c 'select 1' &> /dev/null && break
    sleep 1
  done
  env_args+=(-e "DATABASE_URL=postgres://miniflux:smoke@db/miniflux?sslmode=disable" -e RUN_MIGRATIONS=1)
}
smoke_down() {
  docker rm -f "smoke-miniflux-db-$$" &> /dev/null || :
  docker network rm "${SMOKE_NETWORK:-smoke-miniflux-net-$$}" &> /dev/null || :
}

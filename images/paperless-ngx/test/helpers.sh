#!/usr/bin/env bash
# Helper for scripts/smoke.sh and test/smoke.sh: paperless-ngx needs PostgreSQL and a Redis-compatible server.
# smoke_up starts digest-pinned postgres and valkey on a fresh network, sets SMOKE_NETWORK and adds
# PAPERLESS_DBHOST and PAPERLESS_REDIS to env_args; smoke_down removes them. Names are per process.
smoke_pg_image="postgres:17-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325"
smoke_redis_image="docker.io/valkey/valkey:9@sha256:418652cfb58ef879d4978c33553735d7147016032d5aefaa14c828e611eb9dfd"
smoke_up() {
  SMOKE_NETWORK="smoke-paperless-net-$$"
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name "smoke-paperless-db-$$" --network "$SMOKE_NETWORK" --network-alias db \
    -e POSTGRES_USER=paperless -e POSTGRES_PASSWORD=paperless -e POSTGRES_DB=paperless "$smoke_pg_image" > /dev/null
  docker run -d --name "smoke-paperless-redis-$$" --network "$SMOKE_NETWORK" --network-alias redis \
    "$smoke_redis_image" > /dev/null
  local _
  # pg_isready can answer during the init-time restart; require a real query on the final server.
  for _ in $(seq 1 60); do
    docker exec "smoke-paperless-db-$$" psql -qtA -U paperless -d paperless -c 'select 1' &> /dev/null && break
    sleep 1
  done
  for _ in $(seq 1 30); do
    [[ "$(docker exec "smoke-paperless-redis-$$" valkey-cli ping 2> /dev/null || :)" == PONG ]] && break
    sleep 1
  done
  env_args+=(-e "PAPERLESS_DBHOST=db" -e "PAPERLESS_REDIS=redis://redis:6379")
}
smoke_down() {
  docker rm -f "smoke-paperless-db-$$" "smoke-paperless-redis-$$" &> /dev/null || :
  docker network rm "${SMOKE_NETWORK:-smoke-paperless-net-$$}" &> /dev/null || :
}

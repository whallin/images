#!/usr/bin/env bash
# Helper for scripts/smoke.sh and test/smoke.sh: keeper needs PostgreSQL and a Redis-compatible server.
# smoke_up starts digest-pinned postgres and valkey on a fresh network, sets SMOKE_NETWORK and adds
# DATABASE_URL and REDIS_URL to env_args; smoke_down removes them. Names are per process.
smoke_pg_image="postgres:17-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325"
smoke_redis_image="docker.io/valkey/valkey:9@sha256:418652cfb58ef879d4978c33553735d7147016032d5aefaa14c828e611eb9dfd"
smoke_up() {
  SMOKE_NETWORK="smoke-keeper-net-$$"
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name "smoke-keeper-db-$$" --network "$SMOKE_NETWORK" --network-alias db \
    -e POSTGRES_USER=keeper -e POSTGRES_PASSWORD=smoke -e POSTGRES_DB=keeper "$smoke_pg_image" > /dev/null
  docker run -d --name "smoke-keeper-redis-$$" --network "$SMOKE_NETWORK" --network-alias redis \
    "$smoke_redis_image" > /dev/null
  local _
  # pg_isready can answer during the init-time restart; require a real query on the final server.
  for _ in $(seq 1 60); do
    docker exec "smoke-keeper-db-$$" psql -qtA -U keeper -d keeper -c 'select 1' &> /dev/null && break
    sleep 1
  done
  for _ in $(seq 1 30); do
    [[ "$(docker exec "smoke-keeper-redis-$$" valkey-cli ping 2> /dev/null || :)" == PONG ]] && break
    sleep 1
  done
  env_args+=(-e "DATABASE_URL=postgres://keeper:smoke@db:5432/keeper" -e "REDIS_URL=redis://redis:6379")
}
smoke_down() {
  docker rm -f "smoke-keeper-db-$$" "smoke-keeper-redis-$$" &> /dev/null || :
  docker network rm "${SMOKE_NETWORK:-smoke-keeper-net-$$}" &> /dev/null || :
}

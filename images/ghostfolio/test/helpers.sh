#!/usr/bin/env bash
# Helper for scripts/smoke.sh and test/smoke.sh: Ghostfolio needs PostgreSQL and a Redis-compatible server.
# smoke_up starts digest-pinned postgres and valkey (with a password) on a fresh network, sets SMOKE_NETWORK
# and adds DATABASE_URL and REDIS_* to env_args; smoke_down removes them. Names are per process.
smoke_pg_image="postgres:17-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325"
smoke_redis_image="docker.io/valkey/valkey:9@sha256:418652cfb58ef879d4978c33553735d7147016032d5aefaa14c828e611eb9dfd"
smoke_up() {
  SMOKE_NETWORK="smoke-ghostfolio-net-$$"
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name "smoke-ghostfolio-db-$$" --network "$SMOKE_NETWORK" --network-alias db \
    -e POSTGRES_USER=ghostfolio -e POSTGRES_PASSWORD=smoke -e POSTGRES_DB=ghostfolio "$smoke_pg_image" > /dev/null
  docker run -d --name "smoke-ghostfolio-redis-$$" --network "$SMOKE_NETWORK" --network-alias redis \
    "$smoke_redis_image" valkey-server --requirepass smoke > /dev/null
  local _
  # pg_isready can answer during the init-time restart; require a real query on the final server.
  for _ in $(seq 1 60); do
    docker exec "smoke-ghostfolio-db-$$" psql -qtA -U ghostfolio -d ghostfolio -c 'select 1' &> /dev/null && break
    sleep 1
  done
  for _ in $(seq 1 30); do
    [[ "$(docker exec "smoke-ghostfolio-redis-$$" valkey-cli -a smoke ping 2> /dev/null || :)" == PONG ]] && break
    sleep 1
  done
  env_args+=(-e "DATABASE_URL=postgresql://ghostfolio:smoke@db:5432/ghostfolio"
    -e REDIS_HOST=redis -e REDIS_PORT=6379 -e REDIS_PASSWORD=smoke)
}
smoke_down() {
  docker rm -f "smoke-ghostfolio-db-$$" "smoke-ghostfolio-redis-$$" &> /dev/null || :
  docker network rm "${SMOKE_NETWORK:-smoke-ghostfolio-net-$$}" &> /dev/null || :
}

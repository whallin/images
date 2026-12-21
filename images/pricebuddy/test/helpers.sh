#!/usr/bin/env bash
# Helper for scripts/smoke.sh and test/smoke.sh: PriceBuddy needs PostgreSQL, and Valkey for the redis
# drivers test. smoke_up starts digest-pinned postgres and valkey (with a password) on a fresh network, sets
# SMOKE_NETWORK and adds the DB_* settings to env_args; smoke_down removes them. Names are per process.
smoke_pg_image="postgres:18-alpine@sha256:8b91ad9fee480dd9c050dd82285299bd6922db2a7cf19afb00fdb936ec561ce5"
smoke_redis_image="docker.io/valkey/valkey:9@sha256:418652cfb58ef879d4978c33553735d7147016032d5aefaa14c828e611eb9dfd"
smoke_up() {
  SMOKE_NETWORK="smoke-pricebuddy-net-$$"
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name "smoke-pricebuddy-db-$$" --network "$SMOKE_NETWORK" --network-alias db \
    -e POSTGRES_USER=pricebuddy -e POSTGRES_PASSWORD=smoke -e POSTGRES_DB=pricebuddy "$smoke_pg_image" > /dev/null
  docker run -d --name "smoke-pricebuddy-redis-$$" --network "$SMOKE_NETWORK" --network-alias redis \
    "$smoke_redis_image" valkey-server --requirepass smoke > /dev/null
  local _
  # pg_isready can answer during the init-time restart; require a real query on the final server.
  for _ in $(seq 1 60); do
    docker exec "smoke-pricebuddy-db-$$" psql -qtA -U pricebuddy -d pricebuddy -c 'select 1' &> /dev/null && break
    sleep 1
  done
  for _ in $(seq 1 30); do
    [[ "$(docker exec "smoke-pricebuddy-redis-$$" valkey-cli -a smoke ping 2> /dev/null || :)" == PONG ]] && break
    sleep 1
  done
  # DB_PORT is set because upstream's start script waits on 3306 unless it is.
  env_args+=(-e DB_CONNECTION=pgsql -e DB_HOST=db -e DB_PORT=5432 -e DB_DATABASE=pricebuddy
    -e DB_USERNAME=pricebuddy -e DB_PASSWORD=smoke)
}
smoke_down() {
  docker rm -f "smoke-pricebuddy-db-$$" "smoke-pricebuddy-redis-$$" &> /dev/null || :
  docker network rm "${SMOKE_NETWORK:-smoke-pricebuddy-net-$$}" &> /dev/null || :
}

#!/usr/bin/env bash
# Helper containers for the smoke and compare runs (sourced by scripts/smoke.sh and test/smoke.sh):
# AIOMetadata refuses to start without Redis 8+/Valkey 9+ (hash field expiry, HSETEX), so a Valkey
# runs on a private network and REDIS_URL points at it. SQLite (the default DATABASE_URI) needs nothing.
SMOKE_VALKEY="valkey/valkey:9-alpine"

smoke_up() {
  SMOKE_NETWORK="smoke-aiometadata-net-$$"
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name "smoke-aiometadata-redis-$$" --network "$SMOKE_NETWORK" --network-alias redis \
    "$SMOKE_VALKEY" > /dev/null
  local _
  for _ in $(seq 1 50); do
    docker exec "smoke-aiometadata-redis-$$" valkey-cli ping 2> /dev/null | grep -q PONG && break
    sleep 0.2
  done
  env_args+=(-e REDIS_URL=redis://redis:6379)
}

smoke_down() {
  docker rm -f "smoke-aiometadata-redis-$$" &> /dev/null || :
  docker network rm "smoke-aiometadata-net-$$" &> /dev/null || :
}

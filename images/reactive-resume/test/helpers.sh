#!/usr/bin/env bash
# Helper containers for the smoke and compare runs (sourced by scripts/smoke.sh and test/smoke.sh):
# Reactive Resume needs PostgreSQL (it runs its migrations at boot); a throwaway one runs on a private
# network and DATABASE_URL points at it. Storage is local and Redis is optional, so nothing else is started.
SMOKE_POSTGRES="postgres:18-alpine"

smoke_up() {
  SMOKE_NETWORK="smoke-rr-net-$$"
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name "smoke-rr-pg-$$" --network "$SMOKE_NETWORK" --network-alias postgres \
    -e POSTGRES_PASSWORD=smoke -e POSTGRES_DB=resume "$SMOKE_POSTGRES" > /dev/null
  local _
  for _ in $(seq 1 100); do
    # The entrypoint restarts the server once after initdb: wait for a real query over TCP.
    docker exec "smoke-rr-pg-$$" psql -h 127.0.0.1 -U postgres -d resume -tAc 'select 1' 2> /dev/null | grep -q 1 && break
    sleep 0.3
  done
  env_args+=(-e DATABASE_URL=postgresql://postgres:smoke@postgres:5432/resume)
}

smoke_down() {
  docker rm -f "smoke-rr-pg-$$" &> /dev/null || :
  docker network rm "smoke-rr-net-$$" &> /dev/null || :
}

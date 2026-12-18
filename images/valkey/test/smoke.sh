#!/usr/bin/env bash
# Valkey smoke test (IMAGE_REF): starts the image as uid 999 and checks
#   1. `valkey-cli ping` over exec (the healthcheck form) answers PONG, and SET/GET round-trips
#   2. a TCP client from a second container on the same network is not refused (protected mode off)
#   3. the same under --read-only, --cap-drop ALL and a tmpfs /tmp, with /data on a named volume
#      (chowned to 999:999 from the image) where a SAVE writes dump.rdb and a restart reloads it
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-valkey-$$" vol="smoke-valkey-data-$$" net="smoke-valkey-net-$$"
trap 'docker rm -f "$name" "$name-c" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :; docker network rm "$net" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }
cli() { docker exec "$name" valkey-cli "$@"; }
wait_ping() {
  for _ in $(seq 1 100); do
    [[ "$(cli ping 2> /dev/null || :)" == PONG ]] && return 0
    sleep 0.2
  done
  fail "valkey did not answer PING"
}

docker network create "$net" > /dev/null
docker volume create "$vol" > /dev/null
run() {
  docker run -d --name "$name" --network "$net" --user 999:999 --read-only --cap-drop ALL \
    --security-opt no-new-privileges --tmpfs /tmp:uid=999,gid=999 -v "$vol:/data" "$ref" > /dev/null
}

run
wait_ping
[[ "$(cli set smoke hello)" == OK ]] || fail "SET failed"
[[ "$(cli get smoke)" == hello ]] || fail "GET failed"
[[ "$(cli eval 'return 1+1' 0)" == 2 ]] || fail "Lua scripting failed"
[[ "$(cli info server | grep -c '^valkey_version:9')" == 1 ]] || fail "unexpected version"

# A peer on the bridge network connects without a password (protected mode is off in this build).
[[ "$(docker run --rm --name "$name-c" --network "$net" --user 999:999 --entrypoint valkey-cli "$ref" -h "$name" ping)" == PONG ]] \
  || fail "peer connection refused"

# Persistence on the named volume: SHUTDOWN saves on SIGTERM-equivalent, a new container reloads it.
cli save > /dev/null || fail "SAVE failed (is /data writable by 999?)"
docker rm -f "$name" > /dev/null
run
wait_ping
[[ "$(cli get smoke)" == hello ]] || fail "data did not survive a restart"
echo "valkey smoke test passed"

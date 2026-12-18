#!/usr/bin/env bash
# Miniflux smoke test (IMAGE_REF), under --read-only, --cap-drop ALL and uid 65532, against PostgreSQL from
# test/helpers.sh:
#   1. migrations run, /healthcheck answers OK, the login page is served
#   2. an admin created at start (CREATE_ADMIN) can log in through the API
#   3. `docker stop` ends the container promptly (SIGTERM)
set -euo pipefail

cd "${0%/*}"
# shellcheck disable=SC1091
source ./helpers.sh
ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-miniflux-$$"
env_args=()
trap 'docker rm -f "$name" &> /dev/null || :; smoke_down' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

smoke_up
docker run -d --name "$name" --network "$SMOKE_NETWORK" --read-only --cap-drop ALL \
  --security-opt no-new-privileges "${env_args[@]}" \
  -e CREATE_ADMIN=1 -e ADMIN_USERNAME=smoke -e ADMIN_PASSWORD=smoke-test-password-1 \
  -p 127.0.0.1::8080 "$ref" > /dev/null
hp="$(docker port "$name" 8080/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"

for _ in $(seq 1 120); do
  curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/healthcheck" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "miniflux stopped before it was ready"
  sleep 0.5
done
[[ "$(curl -fsS --max-time 5 "http://127.0.0.1:$hp/healthcheck")" == OK ]] || fail "healthcheck is not OK"
curl -fsS --max-time 5 "http://127.0.0.1:$hp/" | grep -qi '<form' || fail "login page not served"

me="$(curl -fsS --max-time 5 -u smoke:smoke-test-password-1 "http://127.0.0.1:$hp/v1/me")"
grep -q '"username":"smoke"' <<< "$me" || fail "admin login failed"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 9 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "miniflux smoke test passed"

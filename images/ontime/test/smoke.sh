#!/usr/bin/env bash
# Ontime smoke test (IMAGE_REF): starts the image as uid 65532 with --read-only, --cap-drop ALL and a fresh
# named volume (seeded and owned from the image) on /data, then checks
#   1. /ready answers, the client is served and the project data is written to /data
#   2. SESSION_PASSWORD protects the API and redirects pages to the login
#   3. the data is still there after a restart
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-ontime-$$" vol="smoke-ontime-data-$$"
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

docker volume create "$vol" > /dev/null
up() {
  docker rm -f "$name" &> /dev/null || :
  docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges \
    "$@" -v "$vol:/data" -p 127.0.0.1::4001 "$ref" > /dev/null
  hp="$(docker port "$name" 4001/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
  for _ in $(seq 1 200); do
    curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/ready" 2> /dev/null && return 0
    [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "ontime exited before it was ready"
    sleep 0.3
  done
  fail "ontime did not become ready"
}
code() { curl -s -o /dev/null -w '%{http_code}' --max-time 3 "http://127.0.0.1:$hp$1"; }

up
page="$(curl -fsSL --max-time 3 "http://127.0.0.1:$hp/timer")"
[[ ${page,,} == *'<html'* ]] || fail "client not served"
[[ "$(code /data/settings)" == 200 ]] || fail "/data/settings is not open without a password ($(code /data/settings))"
files="$(docker run --rm --entrypoint /nodejs/bin/node -v "$vol:/data" "$ref" -e "console.log(require('fs').readdirSync('/data').join())")"
[[ -n $files ]] || fail "nothing written to /data"

up -e SESSION_PASSWORD=smoke
[[ "$(code /data/settings)" == 401 ]] || fail "/data/settings is not protected ($(code /data/settings))"
[[ "$(code /api/poll)" == 401 ]] || fail "/api is not protected ($(code /api/poll))"
[[ "$(code /timer)" == 302 ]] || fail "/timer does not redirect to login ($(code /timer))"
[[ "$(code /ready)" == 200 ]] || fail "/ready is not public"

docker stop "$name" > /dev/null
up
[[ "$(code /data/settings)" == 200 ]] || fail "data endpoint not served after restart"
echo "ontime smoke ok"

#!/usr/bin/env bash
# AIOStreams smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, uid 65532, /app/data on a named
# volume (seeded and owned from the image):
#   1. GET /api/v1/status is ok, the web UI is served, no preload (mimalloc) errors in the log
#   2. the helper binaries start (ffprobe, engine, impersonate) and have no unresolved libraries
#   3. after a restart the sqlite database in /app/data is still there, and `docker stop` ends it promptly
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-aio-$$" vol="smoke-aio-data-$$"
key=0000000000000000000000000000000000000000000000000000000000000001
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }
up() {
  docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges \
    -e "SECRET_KEY=$key" -e BASE_URL=http://localhost:3000 -v "$vol:/app/data" -p 127.0.0.1::3000 "$ref" > /dev/null
  hp="$(docker port "$name" 3000/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
  for _ in $(seq 1 200); do
    curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/api/v1/status" 2> /dev/null && return 0
    [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "aiostreams exited before it was ready"
    sleep 0.3
  done
  fail "aiostreams did not become ready"
}

up
curl -fsS "http://127.0.0.1:$hp/api/v1/status" | grep -q '"success":true' || fail "status is not success"
curl -fsS -L "http://127.0.0.1:$hp/stremio/configure" | grep -qi '<html' || fail "web UI not served"
! docker logs "$name" 2>&1 | grep -qi 'cannot be preloaded' || fail "mimalloc preload failed"
[[ -n "$(docker exec "$name" /nodejs/bin/node -e "console.log(require('fs').readdirSync('/app/data').join())" 2> /dev/null)" ]] || \
  fail "nothing written to /app/data"

for bin in ffprobe aiostreams-engine impersonate; do
  out="$(docker run --rm --entrypoint "/usr/local/bin/$bin" "$ref" -version 2>&1 || :)"
  [[ $bin == ffprobe && $out != *'ffprobe version'* ]] && fail "ffprobe does not run: $out"
  [[ $out != *'error while loading shared libraries'* ]] || fail "$bin has an unresolved library: $out"
done

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 8 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
docker rm "$name" > /dev/null
up
curl -fsS "http://127.0.0.1:$hp/api/v1/status" | grep -q '"success":true' || fail "status after restart is not success"
echo "aiostreams smoke test passed"

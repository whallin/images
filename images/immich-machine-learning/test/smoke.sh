#!/usr/bin/env bash
# Immich machine learning smoke test (IMAGE_REF): as uid 1000 with a read-only root, all capabilities dropped and
# tmpfs for /tmp and /cache, then checks:
#   1. /ping answers "pong"
#   2. /predict rejects a request without its form fields with 422 (the app and its dependencies imported)
#   3. the gunicorn arbiter and a worker are running
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-iml-$$"
trap 'docker rm -f "$name" &> /dev/null || :' EXIT

docker run -d --name "$name" --user 1000:1000 --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /tmp:uid=1000,gid=1000 --tmpfs /cache:uid=1000,gid=1000 -p 127.0.0.1::3003 "$ref" > /dev/null
p="$(docker port "$name" 3003/tcp)"; p="${p%%$'\n'*}"; url="http://127.0.0.1:${p##*:}"
fail() { docker logs "$name" >&2; echo "$1" >&2; exit 1; }

for _ in $(seq 1 120); do
  [[ "$(curl -s --max-time 2 "$url/ping" || :)" == pong ]] && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "container stopped before /ping answered"
  sleep 1
done
[[ "$(curl -s --max-time 2 "$url/ping")" == pong ]] || fail "/ping did not answer pong"

code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -X POST "$url/predict")"
[[ $code == 422 ]] || fail "/predict without input returned $code, expected 422"

[[ "$(docker top "$name" -eo args | grep -c gunicorn)" -ge 2 ]] || fail "expected the gunicorn arbiter and a worker"
echo "immich-machine-learning smoke test passed"

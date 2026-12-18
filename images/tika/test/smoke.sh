#!/usr/bin/env bash
# Starts the image, checks the server answers, extracts text through the forked parser JVM (/tika)
# and metadata (/rmeta). Gets IMAGE_REF.
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-tika-$$"
trap 'docker rm -f "$name" &> /dev/null || :' EXIT

docker run -d --name "$name" --read-only --cap-drop ALL --tmpfs /tmp -p 127.0.0.1::9998 "$ref" > /dev/null
port="$(docker port "$name" 9998/tcp)"; port="${port%%$'\n'*}"; port="${port##*:}"
base="http://127.0.0.1:$port"
for _ in $(seq 1 180); do
  curl -fsS -o /dev/null --max-time 2 "$base/tika" 2> /dev/null && break
  sleep 0.5
done
curl -fsS "$base/tika" > /dev/null || { docker logs "$name" >&2; echo "not ready" >&2; exit 1; }

out="$(printf '<html><body><p>Smoke \xc3\xa5\xc3\xa4\xc3\xb6 test</p></body></html>' \
  | curl -fsS --max-time 60 -X PUT -H 'Content-Type: text/html' -H 'Accept: text/plain' --data-binary @- "$base/tika")" \
  || { docker logs "$name" >&2; echo "/tika failed" >&2; exit 1; }
[[ "$out" == *"Smoke åäö test"* ]] || { echo "unexpected /tika output: $out" >&2; exit 1; }
printf 'hello' | curl -fsS --max-time 60 -X PUT -H 'Content-Type: text/plain' --data-binary @- "$base/rmeta" \
  | grep -q 'Content-Type' || { docker logs "$name" >&2; echo "/rmeta failed" >&2; exit 1; }
echo "tika smoke passed"

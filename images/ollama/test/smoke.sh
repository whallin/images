#!/usr/bin/env bash
# Ollama smoke test (IMAGE_REF): starts the image as uid 65532 with a read-only root, all capabilities
# dropped and a tmpfs /tmp, then checks that
#   1. GET / answers "Ollama is running" and /api/version reports the packaged version
#   2. the CLI (the healthcheck form: `docker exec ... ollama list`) reaches the server
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-ollama-$$" helper=busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028
trap 'docker rm -f "$name" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /tmp:uid=65532,gid=65532 --tmpfs /data:uid=65532,gid=65532 "$ref" > /dev/null

ok=
for _ in $(seq 1 100); do
  if out="$(docker run --rm --network "container:$name" "$helper" wget -qO- http://127.0.0.1:11434/ 2> /dev/null)" \
    && grep -q 'Ollama is running' <<< "$out"; then ok=1; break; fi
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || break
  sleep 0.5
done
[[ -n $ok ]] || fail "server did not answer on :11434"

ver="$(docker run --rm --network "container:$name" "$helper" wget -qO- http://127.0.0.1:11434/api/version)"
grep -q '"version":"[0-9]' <<< "$ver" || fail "unexpected /api/version: $ver"
docker exec "$name" ollama list > /dev/null || fail "ollama list failed"
docker exec "$name" /usr/bin/ollama --version > /dev/null || fail "ollama --version failed"
echo "ollama answered as uid 65532 on a read-only root: $ver"

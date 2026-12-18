#!/usr/bin/env bash
# Starts the image on a fresh /config with a minimal configuration, waits for the HTTP API, checks that
# s6 is PID 1 and that a pure-Python package installs into /config/deps at runtime and imports.
set -euo pipefail
ref="${IMAGE_REF:?}"
c="smoke-home-assistant-custom" v="$c-config"
cleanup() { docker rm -f "$c" > /dev/null 2>&1 || :; docker volume rm -f "$v" > /dev/null 2>&1 || :; }
trap cleanup EXIT
cleanup

docker volume create "$v" > /dev/null
# The volume is seeded through a throwaway container from the image itself (it keeps busybox for s6).
docker run --rm -v "$v:/config" --entrypoint /bin/sh "$ref" -c \
  'printf "homeassistant:\n  name: Smoke\nhttp:\napi:\n" > /config/configuration.yaml'
docker run -d --name "$c" -v "$v:/config" -p 127.0.0.1::8123 "$ref" > /dev/null
hp="$(docker port "$c" 8123/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"

end=$((SECONDS + 280)); code=000
until [[ $code == 401 || $code == 200 ]]; do
  [[ "$(docker inspect -f '{{.State.Running}}' "$c")" == true ]] || { docker logs "$c" >&2; echo "stopped early" >&2; exit 1; }
  (( SECONDS < end )) || { docker logs "$c" | tail -50 >&2; echo "/api/ not up (last code $code)" >&2; exit 1; }
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "http://127.0.0.1:$hp/api/" || :)"
  sleep 1
done
echo "api answered $code"

[[ "$(docker exec "$c" cat /proc/1/comm)" == s6-svscan ]] || { docker exec "$c" cat /proc/1/comm >&2; echo "PID 1 is not s6" >&2; exit 1; }
docker exec "$c" uv pip install --target /config/deps six
docker exec -e PYTHONPATH=/config/deps "$c" python -c 'import six, sys; assert six.__file__.startswith("/config/deps"), six.__file__; print("six", six.__version__)'
docker exec "$c" python -c 'import homeassistant.const as c; print("core", c.__version__)'
curl -fsS -o /dev/null "http://127.0.0.1:$hp/" && echo "frontend root ok"

#!/usr/bin/env bash
# Runs the image read-only with a tmpfs /config, no capabilities and a numeric user, and checks that Tautulli
# answers /status and writes its config and database under /config.
set -euo pipefail

name="tautulli-smoke-$$"
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT

docker run -d --name "$name" --read-only --cap-drop ALL --tmpfs /tmp --tmpfs /config:uid=1000,gid=1000 \
  "$IMAGE_REF" >/dev/null

for _ in $(seq 1 60); do
  ip=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$name")
  if [ -n "$ip" ] && curl -fsS "http://$ip:8181/status" | grep -q .; then break; fi
  sleep 1
done
curl -fsS "http://$ip:8181/status" >/dev/null || { docker logs "$name" 2>&1 | tail -30; exit 1; }

docker exec "$name" /usr/bin/python3 -c \
  'import os,sys; sys.exit(0 if os.path.isfile("/config/config.ini") and os.path.isfile("/config/tautulli.db") else 1)' \
  || { echo "config.ini/tautulli.db missing from /config"; exit 1; }
echo "tautulli smoke ok"

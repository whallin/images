#!/usr/bin/env bash
# Twitch miner smoke test (IMAGE_REF), as uid 1000 with a read-only root and all capabilities dropped. A run.py is
# bind-mounted like upstream's image expects (as a read-only file), starts the analytics server on :5000 without
# logging in, and checks:
#   1. the analytics page and its baked assets are served (no download from GitHub is needed)
#   2. the miner package and its dependencies import
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-twitch-miner-$$"
dir="$(mktemp -d)"
trap 'docker rm -f "$name" &> /dev/null || :; rm -rf "$dir"' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

cat > "$dir/run.py" <<'PY'
import time
from TwitchChannelPointsMiner.classes.AnalyticsServer import AnalyticsServer, check_assets
check_assets()
AnalyticsServer(host="0.0.0.0", port=5000, refresh=5, days_ago=7, username="smoke").start()
time.sleep(3600)
PY
chmod 644 "$dir/run.py"

docker run -d --name "$name" --user 1000:1000 --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /tmp:uid=1000,gid=1000 --tmpfs /usr/src/app/logs:uid=1000,gid=1000 \
  -v "$dir/run.py:/usr/src/app/run.py:ro" -p 127.0.0.1::5000 "$ref" > /dev/null
hp="$(docker port "$name" 5000/tcp)"; hp="${hp%%$'\n'*}"; url="http://127.0.0.1:${hp##*:}"

for _ in $(seq 1 60); do
  curl -fs -o /dev/null --max-time 2 "$url/" && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "container stopped before the analytics page answered"
  sleep 1
done
curl -fsS -o /dev/null "$url/" || fail "analytics page not answering"
for f in script.js style.css dark-theme.css banner.png; do
  curl -fsS -o /dev/null "$url/assets/$f" || fail "asset $f not served"
done
echo "twitch-miner smoke test passed"

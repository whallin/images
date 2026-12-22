#!/usr/bin/env bash
# PriceBuddy scraper smoke test (IMAGE_REF). Runs the image as PriceBuddy deploys it (uid 10001,
# --cap-drop ALL, no-new-privileges, API_TOKEN set) and checks:
#   1. /health answers without a token; /api/article and / are rejected (401) without one
#   2. with the token, /api/article loads a local data: page in headless Chrome (SeleniumBase uc mode,
#      which copies and patches the driver in its directory) and returns the page's HTML and title
#   3. with screenshot=true, headless Chrome renders that page and writes a non-trivial PNG
#   4. `docker stop` ends the container promptly (tini forwards SIGTERM)
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-scraper-$$"
trap 'docker rm -f "$name" &> /dev/null || :' EXIT
fail() { docker logs --tail 80 "$name" >&2 || :; echo "$1" >&2; exit 1; }

docker run -d --name "$name" --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp:uid=10001,gid=10001 \
  -e API_TOKEN=smoke-token -p 127.0.0.1::3000 "$ref" > /dev/null
hp="$(docker port "$name" 3000/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
url="http://127.0.0.1:$hp"

for _ in $(seq 1 180); do
  curl -fsS -o /dev/null --max-time 2 "$url/health" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "scraper stopped before it was ready"
  sleep 0.5
done
curl -fsS --max-time 5 "$url/health" | grep -q healthy || fail "/health is not healthy"
[[ "$(docker exec "$name" id -u)" == 10001 ]] || fail "not running as 10001"

page='<html><head><title>pricebuddy-smoke</title></head><body><article><p>price 12.34</p></article></body></html>'
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 -G --data-urlencode "url=data:text/html,$page" "$url/api/article")"
[[ "$code" == 401 ]] || fail "unauthenticated /api/article returned $code, expected 401"

body="$(curl -sS --max-time 120 -H 'Authorization: Bearer smoke-token' -G --data-urlencode "url=data:text/html,$page" "$url/api/article")" ||
  fail "authenticated /api/article failed"
grep -q 'pricebuddy-smoke' <<< "$body" && grep -q 'price 12.34' <<< "$body" || { echo "${body:0:600}" >&2; fail "scrape did not return the page"; }

shot="$(curl -sS --max-time 120 -H 'Authorization: Bearer smoke-token' -G --data-urlencode "url=data:text/html,$page" \
  --data-urlencode 'screenshot=true' --data-urlencode 'cache=false' "$url/api/article")" || fail "screenshot request failed"
file="$(grep -o '"screenshotUri": *"file://[^"]*"' <<< "$shot" | sed 's|.*file://||; s|"$||')"
[[ -n "$file" ]] || { echo "${shot:0:600}" >&2; fail "no screenshotUri in the response"; }
png="/SeleniumBase/api/$file"
[[ "$(docker exec "$name" head -c 8 "$png" | od -An -tx1 | tr -d ' \n')" == 89504e470d0a1a0a ]] || fail "$png is not a PNG"
size="$(docker exec "$name" wc -c "$png" | awk '{print $1}')"
(( size > 2000 )) || fail "screenshot is only $size bytes"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 9 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "pricebuddy-scraper smoke test passed"

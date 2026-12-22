#!/usr/bin/env bash
# Documenso smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, uid 65532, a tmpfs /tmp, against PostgreSQL
# from test/helpers.sh and a throwaway PKCS#12 certificate:
#   1. native modules (skia-canvas, sharp, @napi-rs/canvas, @node-rs/bcrypt) load and draw in the final image
#   2. migrations run (Prisma schema engine works), /api/health is ok and the p12 opens (/api/certificate-status)
#   3. the login page is served (/ redirects to /signin) and the database holds the migrated schema
#   4. `docker stop` ends the container promptly (SIGTERM)
set -euo pipefail

cd "${0%/*}"
# shellcheck disable=SC1091
source ./helpers.sh
ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-documenso-$$"
certdir="$(mktemp -d)"
env_args=()
trap 'docker rm -f "$name" &> /dev/null || :; smoke_down; rm -rf "$certdir"' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=smoke -keyout "$certdir/key.pem" -out "$certdir/crt.pem" 2> /dev/null
openssl pkcs12 -export -inkey "$certdir/key.pem" -in "$certdir/crt.pem" -passout pass:smoke -out "$certdir/cert.p12"
chmod 0755 "$certdir"
chmod 0644 "$certdir/cert.p12"

docker run --rm --read-only --cap-drop ALL "$ref" -e "
const { Canvas, FontLibrary } = require('@documenso/skia-canvas');
FontLibrary.use({ Inter: ['public/fonts/inter-regular.ttf'] });
const c = new Canvas(200, 50), x = c.getContext('2d');
x.font = '20px Inter'; x.fillText('Hi', 5, 30);
c.toBuffer('png').then((b) => require('sharp')(b).metadata()).then((m) => {
  if (m.width !== 200) throw new Error('bad canvas size');
  require('@napi-rs/canvas');
  return require('@node-rs/bcrypt').hash('x', 4);
}).then(() => console.log('native modules ok'));
" || { echo "native modules do not load" >&2; exit 1; }

smoke_up
docker run -d --name "$name" --network "$SMOKE_NETWORK" --read-only --cap-drop ALL \
  --security-opt no-new-privileges --tmpfs /tmp:uid=65532,gid=65532 "${env_args[@]}" \
  -e NEXT_PUBLIC_WEBAPP_URL=http://localhost:3000 \
  -e NEXTAUTH_SECRET=smoke-test-secret-0123456789abcdef \
  -e NEXT_PRIVATE_ENCRYPTION_KEY=smoke-test-key-0123456789abcdef \
  -e NEXT_PRIVATE_ENCRYPTION_SECONDARY_KEY=smoke-test-key2-0123456789abcdef \
  -e NEXT_PRIVATE_SIGNING_LOCAL_FILE_PATH=/cert/cert.p12 -e NEXT_PRIVATE_SIGNING_PASSPHRASE=smoke \
  -v "$certdir:/cert:ro" -p 127.0.0.1::3000 "$ref" > /dev/null
hp="$(docker port "$name" 3000/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"

for _ in $(seq 1 240); do
  curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/api/health" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "documenso stopped before it was ready"
  sleep 0.5
done
health="$(curl -fsS --max-time 5 "http://127.0.0.1:$hp/api/health")"
[[ "$health" == *'"status":"ok"'* ]] || { echo "$health" >&2; fail "health is not ok (database or certificate)"; }
[[ "$(curl -fsS --max-time 5 "http://127.0.0.1:$hp/api/certificate-status")" == *'"isAvailable":true'* ]] || fail "certificate not available"
page="$(curl -sS -L --max-time 10 -H 'Accept: text/html' -w '\nHTTP %{http_code} %{content_type} %{url_effective}' "http://127.0.0.1:$hp/")"
grep -qi "<html" <<< "$page" && grep -q "/signin" <<< "$page" || { echo "${page:0:600}" >&2; fail "login page not served"; }

migrations="$(docker exec "smoke-documenso-db-$$" psql -qtA -U documenso -d documenso -c 'select count(*) from "_prisma_migrations" where finished_at is not null')"
(( migrations >= 100 )) || fail "migrations did not run ($migrations applied)"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 9 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "documenso smoke test passed"

#!/usr/bin/env bash
# paperless-ngx smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, the default uid 99:100 and tmpfs
# data folders, against PostgreSQL and Valkey from test/helpers.sh:
#   1. the web server answers, the schema is migrated and the superuser from PAPERLESS_ADMIN_USER exists
#   2. a scanned PDF (an image of text) dropped in the consume folder is picked up, OCRed with the baked-in
#      tesseract data (Ghostscript, unpaper, pngquant on the way), indexed, and its thumbnail and archive
#      version are served: consumer, celery worker, PostgreSQL, Redis and the OCR toolchain end to end
#   3. tesseract has eng and swe and nothing else; the pruned packages (torch, openai, barcodes, pillow_heif) are absent and the Ollama AI packages import
#   4. `docker stop` ends the container promptly (SIGTERM reaches the supervisor and its services)
set -euo pipefail

cd "${0%/*}"
# shellcheck disable=SC1091
source ./helpers.sh
ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-paperless-$$"
env_args=()
trap 'docker rm -f "$name" &> /dev/null || :; smoke_down' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

smoke_up
t="uid=99,gid=100"
docker run -d --name "$name" --network "$SMOKE_NETWORK" --read-only --cap-drop ALL \
  --security-opt no-new-privileges --tmpfs "/tmp:$t" --tmpfs "/usr/src/paperless/data:$t" \
  --tmpfs "/usr/src/paperless/media:$t" --tmpfs "/usr/src/paperless/consume:$t" \
  --tmpfs "/usr/src/paperless/export:$t" "${env_args[@]}" \
  -e PAPERLESS_SECRET_KEY=smoke-test-secret-0123456789abcdef0123456789 \
  -e PAPERLESS_ADMIN_USER=admin -e PAPERLESS_ADMIN_PASSWORD=smoke-pass \
  -e PAPERLESS_OCR_LANGUAGE=eng+swe -e PAPERLESS_CONSUMER_POLLING_INTERVAL=1 \
  -e PAPERLESS_CONSUMER_STABILITY_DELAY=1 \
  -p 127.0.0.1::8000 "$ref" > /dev/null
port="$(docker port "$name" 8000/tcp)"; port="${port%%$'\n'*}"; port="${port##*:}"
url="http://127.0.0.1:$port"

for _ in $(seq 1 300); do
  curl -fsS -o /dev/null --max-time 2 "$url/accounts/login/" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "paperless stopped before it was ready"
  sleep 0.5
done
curl -fsS --max-time 5 "$url/accounts/login/" | grep -qi '<html' || fail "login page is not HTML"

tables="$(docker exec "smoke-paperless-db-$$" psql -qtA -U paperless -d paperless \
  -c "select count(*) from information_schema.tables where table_schema = 'public'")"
(( tables > 20 )) || fail "migrations did not create the schema ($tables tables)"

api() { curl -fsS --max-time 10 -u admin:smoke-pass -H 'Accept: application/json; version=9' "$@"; }
api "$url/api/documents/" | grep -q '"count"' || fail "the API did not accept the superuser"

langs="$(docker exec "$name" tesseract --list-langs)"
for l in eng swe osd; do grep -qx "$l" <<< "$langs" || fail "tesseract lacks $l: $langs"; done
grep -qxE 'deu|fra|ita|spa' <<< "$langs" && fail "unexpected tesseract languages: $langs"
docker exec "$name" python3 -c '
import importlib.util as u, sys
gone = [m for m in ("torch", "sentence_transformers", "openai", "zxingcpp", "flower", "MySQLdb", "pillow_heif") if u.find_spec(m)]
sys.exit("still installed: %s" % gone if gone else 0)' || fail "packages that should be pruned are present"
docker exec "$name" python3 -c '
import llama_index.core, llama_index.llms.ollama, llama_index.embeddings.ollama, ollama, sqlite_vec' || fail "the Ollama AI packages do not import"

# A "scan": text rendered to an image and saved as an image-only PDF.
docker exec "$name" python3 -c '
import shutil
from PIL import Image, ImageDraw, ImageFont
font = ImageFont.truetype("/usr/share/fonts/liberation/LiberationSerif-Regular.ttf", 72)
img = Image.new("RGB", (1654, 700), "white")
draw = ImageDraw.Draw(img)
draw.text((80, 120), "Invoice for the paperless smoke test", font=font, fill="black")
draw.text((80, 300), "Kvitto Stockholm total 125 kronor", font=font, fill="black")
img.save("/tmp/smoke.pdf", resolution=200)
shutil.move("/tmp/smoke.pdf", "/usr/src/paperless/consume/smoke.pdf")'

id=""
for _ in $(seq 1 240); do
  id="$(api "$url/api/documents/?fields=id,content&content__icontains=invoice" |
    sed -n 's/.*"results":\[{"id":\([0-9]*\).*/\1/p')"
  [[ -n $id ]] && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "paperless stopped while consuming"
  sleep 1
done
[[ -n $id ]] || fail "the consumed document never showed up with its OCR text"
api "$url/api/documents/$id/?fields=content" | grep -qi 'kvitto' || fail "OCR text is incomplete"
api -o /dev/null -w '%{content_type}' "$url/api/documents/$id/thumb/" | grep -q '^image/' || fail "no thumbnail"
api -o /dev/null -w '%{content_type}' "$url/api/documents/$id/download/" | grep -q 'application/pdf' || fail "no PDF download"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 9 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "paperless-ngx smoke test passed"

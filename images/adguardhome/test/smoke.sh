#!/usr/bin/env bash
# Runs as upstream is deployed under hardening: uid 65532, read-only root, all capabilities dropped
# except NET_BIND_SERVICE, and checks that the DNS listener on :53 answers (file capability intact).
set -euo pipefail
: "${IMAGE_REF:?}"
# busybox, pinned by digest, only provides nslookup in the container's network namespace.
helper=busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028
c=smoke-adguardhome-dns
conf="$(mktemp -d)"
cleanup() { docker rm -f "$c" "$c-neg" &> /dev/null || :; rm -rf "$conf"; }
trap cleanup EXIT

cat > "$conf/AdGuardHome.yaml" <<'YAML'
http:
  address: 0.0.0.0:3000
dns:
  bind_hosts:
    - 0.0.0.0
  port: 53
  upstream_dns:
    - 127.0.0.1:9
  bootstrap_dns:
    - 127.0.0.1:9
filtering:
  rewrites_enabled: true
  rewrites:
    - domain: smoke.test
      answer: 192.0.2.53
      enabled: true
schema_version: 35
YAML
chmod 777 "$conf"; chmod 666 "$conf/AdGuardHome.yaml"

docker run -d --name "$c" --read-only --cap-drop ALL --cap-add NET_BIND_SERVICE \
  --tmpfs /opt/adguardhome/work:uid=65532,gid=65532 -v "$conf:/opt/adguardhome/conf" "$IMAGE_REF" > /dev/null

[[ "$(docker inspect -f '{{.Config.User}}' "$c")" == 65532:65532 ]] || { echo "not running as 65532" >&2; exit 1; }
ok=
for _ in $(seq 60); do
  if out="$(docker run --rm --network "container:$c" "$helper" nslookup -type=a smoke.test 127.0.0.1 2> /dev/null)" \
    && grep -q '192\.0\.2\.53' <<< "$out"; then ok=1; break; fi
  [[ "$(docker inspect -f '{{.State.Running}}' "$c")" == true ]] || break
  sleep 1
done
[[ -n $ok ]] || { docker logs "$c" >&2; echo "DNS on :53 did not answer as uid 65532" >&2; exit 1; }
echo "DNS on :53 answered as uid 65532 with a read-only root and only NET_BIND_SERVICE"

# Documented failure mode, informational only: without NET_BIND_SERVICE in the bounding set the
# kernel refuses to exec a binary carrying the file capability.
if docker run --rm --name "$c-neg" --cap-drop ALL "$IMAGE_REF" --version &> /dev/null; then
  echo "note: started without NET_BIND_SERVICE"
else
  echo "as documented: without cap_add NET_BIND_SERVICE the container does not start"
fi
docker run --name "$c-neg" -d -p 127.0.0.1::3000 "$IMAGE_REF" > /dev/null; sleep 3; docker ps -a --filter name="$c-neg"; docker logs "$c-neg" 2>&1 | tail -20

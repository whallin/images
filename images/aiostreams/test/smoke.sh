#!/usr/bin/env bash
ref="${IMAGE_REF:?IMAGE_REF}"
key=0000000000000000000000000000000000000000000000000000000000000001
probe() {
  local n="$1" img="$2"; shift 2
  docker run -d --name "$n" -e "SECRET_KEY=$key" -e BASE_URL=http://localhost:3000 "$@" "$img" > /dev/null
  sleep 8; a=$(docker stats --no-stream --format '{{.MemUsage}}' "$n")
  sleep 20; b=$(docker stats --no-stream --format '{{.MemUsage}}' "$n")
  echo "=== $n 8s ${a%% /*} 28s ${b%% /*}"
  docker rm -f "$n" > /dev/null
}
for r in 1 2; do
probe base-$r "$ref"
probe up-$r ghcr.io/viren070/aiostreams:v2.39.2
probe semi4-$r "$ref" -e "NODE_OPTIONS=--max-semi-space-size=4 --expose-gc"
probe osize-$r "$ref" -e "NODE_OPTIONS=--max-semi-space-size=8 --expose-gc --optimize-for-size"
probe purge0-$r "$ref" -e MIMALLOC_PURGE_DELAY=0 -e MIMALLOC_RESET_DELAY=0
probe nopreload-$r "$ref" -e LD_PRELOAD=
done
exit 1

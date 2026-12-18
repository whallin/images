#!/usr/bin/env bash
ref="${IMAGE_REF:?IMAGE_REF}"
key=0000000000000000000000000000000000000000000000000000000000000001
probe() {
  local n="$1" img="$2"
  docker run -d --name "$n" -e "SECRET_KEY=$key" -e BASE_URL=http://localhost:3000 "$img" > /dev/null
  sleep 25
  echo "=== $n $img"
  docker stats --no-stream --format '{{.MemUsage}}' "$n"
  docker top "$n" -eo pid,rss,args | cut -c1-150
  docker logs "$n" 2>&1 | cut -c1-220 | tail -15
  docker rm -f "$n" > /dev/null
}
probe aio-ours "$ref"
probe aio-up ghcr.io/viren070/aiostreams:v2.39.2
probe aio-ours2 "$ref"
probe aio-up2 ghcr.io/viren070/aiostreams:v2.39.2
exit 1

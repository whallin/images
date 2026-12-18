# Sourced by scripts/smoke.sh: Postgres (VectorChord) and Valkey on a private network, reachable from
# the server under the aliases `database` and `redis` (what Immich's docker-compose.yml uses).
# Digests are the ones Immich v3.4.3 pins in docker/docker-compose.yml.
SMOKE_NETWORK=smoke-immich-server-net
DB_IMAGE=ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf63357191b76a916ae5eb93464d65c07511da41e3bf7a8416db519b40b1c23
REDIS_IMAGE=docker.io/valkey/valkey:9@sha256:418652cfb58ef879d4978c33553735d7147016032d5aefaa14c828e611eb9dfd

smoke_up() {
  docker network create "$SMOKE_NETWORK" > /dev/null
  docker run -d --name smoke-immich-server-db --network "$SMOKE_NETWORK" --network-alias database \
    -e POSTGRES_PASSWORD=smoke -e POSTGRES_USER=postgres -e POSTGRES_DB=immich \
    -e POSTGRES_INITDB_ARGS=--data-checksums "$DB_IMAGE" > /dev/null
  docker run -d --name smoke-immich-server-redis --network "$SMOKE_NETWORK" --network-alias redis "$REDIS_IMAGE" > /dev/null
  local i
  for ((i = 0; i < 120; i++)); do
    docker exec smoke-immich-server-db pg_isready -U postgres -d immich -h 127.0.0.1 &> /dev/null && return 0
    sleep 1
  done
  docker logs smoke-immich-server-db >&2
  echo "database not ready" >&2
  return 1
}

smoke_down() {
  docker rm -f -v smoke-immich-server-db smoke-immich-server-redis &> /dev/null || :
  docker network rm "$SMOKE_NETWORK" &> /dev/null || :
}

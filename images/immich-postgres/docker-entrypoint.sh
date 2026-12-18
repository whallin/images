#!/usr/bin/env bash
# Entrypoint compatible with ghcr.io/immich-app/postgres, running as uid 999 (no gosu): the data
# volume must already be owned by it. Env: POSTGRES_USER/PASSWORD/DB (or DB_USERNAME/DB_PASSWORD/
# DB_DATABASE_NAME), each also as *_FILE, POSTGRES_INITDB_ARGS, DB_STORAGE_TYPE (SSD or HDD).
# The config for DB_STORAGE_TYPE is written to /var/run/postgresql/postgresql.conf (what
# /etc/postgresql/postgresql.conf links to) unless that file already exists. No
# /docker-entrypoint-initdb.d. Other commands (psql, pg_dump, ...) run as given.
set -Eeuo pipefail

[[ ${1:-postgres} == -* ]] && set -- postgres "$@"

# A volume still mounted at the pre-18 path keeps its cluster in a $PG_MAJOR folder on it; so does
# a cluster in the data/$PG_MAJOR layout.
if [[ $PGDATA == "/var/lib/postgresql/$PG_MAJOR/docker" ]]; then
  while read -r _ _ _ _ mnt _; do
    [[ $mnt == /var/lib/postgresql/data ]] && PGDATA="/var/lib/postgresql/data/$PG_MAJOR"
  done < /proc/self/mountinfo
fi
for previous in "$PGDATA/$PG_MAJOR" "/var/lib/postgresql/data/$PG_MAJOR" "/var/lib/postgresql/$PG_MAJOR"; do
  [[ ! -s $PGDATA/PG_VERSION && -s $previous/PG_VERSION ]] && PGDATA="$previous"
done
export PGDATA

# read_env <NAME> [fallback NAME]: NAME_FILE's content when set, else NAME, else the fallback.
read_env() {
  local v="$1" f="${1}_FILE" fb="${2:-}" fbf="${2:-_}_FILE"
  if [[ -n ${!f:-} && -s ${!f} ]]; then cat "${!f}"
  elif [[ -n ${!v:-} ]]; then printf %s "${!v}"
  elif [[ -n $fb && -n ${!fbf:-} && -s ${!fbf} ]]; then cat "${!fbf}"
  else printf %s "${!fb:-}"; fi
}
POSTGRES_USER="$(read_env POSTGRES_USER DB_USERNAME)"
POSTGRES_PASSWORD="$(read_env POSTGRES_PASSWORD DB_PASSWORD)"
POSTGRES_DB="$(read_env POSTGRES_DB DB_DATABASE_NAME)"
unset POSTGRES_USER_FILE POSTGRES_PASSWORD_FILE POSTGRES_DB_FILE
export POSTGRES_USER POSTGRES_PASSWORD POSTGRES_DB

if [[ $1 == postgres ]]; then
  case "${DB_STORAGE_TYPE^^}" in
    SSD | HDD) ;;
    *) echo "DB_STORAGE_TYPE must be set to 'SSD' or 'HDD'" >&2; exit 1 ;;
  esac
  conf=/var/run/postgresql/postgresql.conf
  if [[ ! -e $conf ]]; then
    sed "s@##PGDATA@$PGDATA@" "/usr/share/immich-postgres/postgresql.${DB_STORAGE_TYPE,,}.conf" > "$conf"
  fi

  if [[ ! -s $PGDATA/PG_VERSION ]]; then
    for dir in /var/lib/postgresql{,/data}{,/[0-9][0-9]} /var/lib/postgresql/[0-9][0-9]/docker{,/[0-9][0-9]}; do
      if [[ -s $dir/PG_VERSION ]]; then
        echo "Found PostgreSQL $(< "$dir/PG_VERSION") in $dir, but no cluster in $PGDATA. A new cluster is not created next to an existing one." >&2
        exit 1
      fi
    done
    [[ -n $POSTGRES_PASSWORD ]] || { echo "empty data directory: set POSTGRES_PASSWORD or POSTGRES_PASSWORD_FILE" >&2; exit 1; }
    user="${POSTGRES_USER:-postgres}" db="${POSTGRES_DB:-$user}"
    read -ra extra <<< "${POSTGRES_INITDB_ARGS:-}"
    # The default locale is LANG (en_US.utf8), as in the official image.
    initdb -D "$PGDATA" -U "$user" --pwfile=<(printf %s "$POSTGRES_PASSWORD") \
      --auth-local=trust --auth-host=scram-sha-256 "${extra[@]}"
    echo 'host all all all scram-sha-256' >> "$PGDATA/pg_hba.conf"
    if [[ $db != postgres ]]; then
      postgres --single -D "$PGDATA" postgres <<< "CREATE DATABASE \"${db//\"/\"\"}\";" > /dev/null
    fi
  fi
fi

exec "$@"

#!/usr/bin/env bash
# Restore a backup.sh dump into a disposable local stack and compare row counts.
# Usage: verify_backup.sh <backup-dir>
set -euo pipefail
umask 077
export SUPABASE_EXPERIMENTAL_STACK_ENABLED=1

backup="$(cd "$1" && pwd)"
workdir="$(cd "$(mktemp -d)" && pwd -P)"
stack=""
destroy_stack() {
  supabase stack destroy --yes --workdir "$stack" >/dev/null || echo "restore stack was not destroyed" >&2
}
cleanup() {
  [ -z "$stack" ] || destroy_stack
  rm -rf "$workdir"
}
trap cleanup EXIT

# Three different ports that are free right now, as named by the system.
free_ports() {
  python3 -c '
import socket
held = [socket.socket() for _ in range(3)]
for s in held:
    s.bind(("127.0.0.1", 0))
print(*(s.getsockname()[1] for s in held))'
}

# Nothing holds the ports until the stack listens on them, so an outgoing
# connection can still take one in between. Then start over on others.
for attempt in 1 2 3; do
  ports="$(free_ports)"
  read -r api_port db_port shadow_port <<<"$ports"
  stack="$workdir/stack-$attempt"
  mkdir -p "$stack/supabase"
  cat > "$stack/supabase/config.toml" <<TOML
project_id = "moyeo-restore-check"
[api]
port = $api_port
[db]
port = $db_port
shadow_port = $shadow_port
major_version = 17
TOML
  if supabase start --runtime native --eager -x studio,analytics,realtime --workdir "$stack" >/dev/null; then
    break
  fi
  echo "restore stack did not start on ports $ports (attempt $attempt of 3)" >&2
  [ "$attempt" -lt 3 ] || exit 1
  destroy_stack
  stack=""
done

export PGHOST=127.0.0.1 PGPORT="$db_port" PGDATABASE=postgres PGUSER=supabase_admin PGPASSWORD=postgres
sql() { psql --no-psqlrc -v ON_ERROR_STOP=1 -qtA "$@"; }

sql --single-transaction \
  -f "$backup/roles.sql" \
  -f "$backup/schema.sql" \
  -c 'set session_replication_role = replica' \
  -f "$backup/data.sql" >/dev/null

# One "table<TAB>rows" line per COPY block in the dump.
awk '
  /^COPY / { table = $2; rows = 0; copying = 1; next }
  copying && /^\\\.$/ { print table "\t" rows; copying = 0; next }
  copying { rows++ }
' "$backup/data.sql" > "$workdir/expected"
[ -s "$workdir/expected" ] || { echo "backup contains no table data" >&2; exit 1; }

while IFS=$'\t' read -r table _; do
  printf '%s\t%s\n' "$table" "$(sql -c "select count(*) from $table" </dev/null)"
done < "$workdir/expected" > "$workdir/restored"

diff "$workdir/expected" "$workdir/restored"
awk -F'\t' '{ rows += $2 } END { print "restored " NR " tables, " rows " rows" }' "$workdir/restored"

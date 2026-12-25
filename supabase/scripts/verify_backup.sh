#!/usr/bin/env bash
# Restore a backup.sh dump into a disposable local stack and compare row counts.
# Usage: verify_backup.sh <backup-dir>
set -euo pipefail
umask 077
export SUPABASE_EXPERIMENTAL_STACK_ENABLED=1

backup="$(cd "$1" && pwd)"
workdir="$(cd "$(mktemp -d)" && pwd -P)"
cleanup() {
  supabase stack destroy --yes --workdir "$workdir" >/dev/null || echo "restore stack was not destroyed" >&2
  rm -rf "$workdir"
}
trap cleanup EXIT

mkdir "$workdir/supabase"
cat > "$workdir/supabase/config.toml" <<'TOML'
project_id = "moyeo-restore-check"
[api]
port = 57321
[db]
port = 57322
shadow_port = 57320
major_version = 17
TOML
supabase start --runtime native --eager -x studio,analytics,realtime --workdir "$workdir" >/dev/null

export PGHOST=127.0.0.1 PGPORT=57322 PGDATABASE=postgres PGUSER=supabase_admin PGPASSWORD=postgres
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

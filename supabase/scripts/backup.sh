#!/usr/bin/env bash
# Dump roles, schema and data from one database.
# Usage: backup.sh <output-dir> [supabase target flags, for example --remote]
set -euo pipefail
umask 077

out="$1"
shift
mkdir -p "$out"
supabase db dump "$@" --role-only -f "$out/roles.sql"
supabase db dump "$@" -f "$out/schema.sql"
supabase db dump "$@" --data-only --use-copy -f "$out/data.sql"

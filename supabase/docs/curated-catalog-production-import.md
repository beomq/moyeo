# Curated catalog production import runbook

This runbook is an operator gate, not authorization to deploy. The importer is pinned to project `cxtswiucbejfbiycotss` and refuses every other production project ref. Never enable shell tracing, print the database URL, or place it in an evidence file.

## 1. Preconditions

1. Work from the reviewed release commit with a clean tree. Record `git rev-parse HEAD` in the change ticket.
2. Independently review and apply migrations in ledger order through at least `202609120002`. Confirm `supabase_migrations.schema_migrations` contains `202609120002`; relation presence alone is not migration provenance.
3. Put PostgreSQL 17 `psql`, `pg_dump`, and `pg_restore` first on `PATH`. Before any connection, the importer requires all three tools to report major version 17 and creates a private machine-readable evidence file. The operator must have a dedicated production database URL for this run; do not use the local `CURATED_CATALOG_DB_URL`, a linked CLI project, or an env file.
4. Use only the reviewed direct endpoint `db.cxtswiucbejfbiycotss.supabase.co:5432` with user `postgres`, or the reviewed session-pooler endpoint `aws-1-ap-northeast-1.pooler.supabase.com:5432` with user `postgres.cxtswiucbejfbiycotss`. The URL must contain exactly `sslmode=verify-full`; weaker, duplicate, or additional connection parameters are rejected. The runtime supplies `PGSSLMODE=verify-full` independently.
5. Use an approved authenticated test account/token for the post-import RPC checks. Do not create a production user merely for this import and do not capture the token in evidence.
6. Reserve a new private backup path on encrypted operator storage. The path must not already exist.

Prepare the shell without echoing the secret value:

```sh
set +x
umask 077
export CURATED_CATALOG_PRODUCTION_DB_URL="$(security find-generic-password -w -s '<approved-keychain-item>')"
BACKUP_DIR="$HOME/private/moyeo-catalog-backups/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -m 700 "$BACKUP_DIR"
BACKUP_PATH="$BACKUP_DIR/curated-catalog-before.dump"
EVIDENCE_DIR="$HOME/private/moyeo-release-evidence/curated-catalog-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -m 700 "$EVIDENCE_DIR"
PREFLIGHT_CLIENT_EVIDENCE="$EVIDENCE_DIR/preflight-postgres17-clients.json"
IMPORT_CLIENT_EVIDENCE="$EVIDENCE_DIR/import-postgres17-clients.json"
```

The keychain item name is operator-specific. Never paste the URL into the command line or ticket. The importer parses it in-process, removes inherited `PG*` overrides, creates a temporary mode-0600 PostgreSQL passfile, and gives child tools only controlled `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSFILE`, and TLS values. It removes the passfile after the run; the password never enters child argv or error evidence.

## 2. Read-only preflight

Run preflight before approving a maintenance window:

```sh
bun run supabase/scripts/import_curated_destination_catalog.ts \
  --production \
  --project-ref cxtswiucbejfbiycotss \
  --confirm-project-ref cxtswiucbejfbiycotss \
  --client-version-evidence "$PREFLIGHT_CLIENT_EVIDENCE" \
  --dry-run | tee "$EVIDENCE_DIR/preflight.json"
```

Expected output is one JSON object with:

```json
{"mode":"production","dryRun":true,"countries":87,"destinations":1023,"sourceHash":"54a0c0a68d7b884a264355ea983da996076f35d6ca9565fc50193f427d24e7b8"}
```

Preflight parses the checked-in CSVs, enforces the exact counts and country/currency policy, opens a `READ ONLY` transaction, checks migration `202609120002` and required relations, and validates the parsed currency exponents and IANA timezones against database catalogs. It performs no catalog DML, creates no backup, and does not need `--backup`.

A missing migration (`required_migration_missing`) is different from missing relations (`catalog_schema_missing`). Resolve ledger or migration review failures before continuing; do not repair the ledger merely because relations happen to exist.

## 3. Authenticated schema-cache gate

Before import, prove PostgREST has registered both RPCs. Set approved values without logging them:

```sh
export SUPABASE_URL='https://cxtswiucbejfbiycotss.supabase.co'
export SUPABASE_ANON_KEY="$(security find-generic-password -w -s '<approved-anon-key-item>')"
export AUTHENTICATED_ACCESS_TOKEN="$(security find-generic-password -w -s '<approved-test-token-item>')"

curl --silent --show-error --fail-with-body \
  "$SUPABASE_URL/rest/v1/rpc/list_curated_destination_countries" \
  -H "apikey: $SUPABASE_ANON_KEY" \
  -H "Authorization: Bearer $AUTHENTICATED_ACCESS_TOKEN" \
  -H 'Content-Type: application/json' \
  --data '{}' > "$EVIDENCE_DIR/pre-import-countries.json"
```

HTTP 200 with an empty or populated JSON array means the RPC is registered. HTTP 404 with PostgREST code `PGRST202` means the migration may be present but the schema cache is not ready. Have the database operator issue the approved PostgREST schema reload notification, then rerun this exact request and require HTTP 200. Other SQL/function errors are migration failures, not cache lag. Do not import while this gate is ambiguous.

## 4. Backup, atomic import, and SQL verification

Run once during the approved window:

```sh
bun run supabase/scripts/import_curated_destination_catalog.ts \
  --production \
  --project-ref cxtswiucbejfbiycotss \
  --confirm-project-ref cxtswiucbejfbiycotss \
  --client-version-evidence "$IMPORT_CLIENT_EVIDENCE" \
  --backup "$BACKUP_PATH" | tee "$EVIDENCE_DIR/import.json"
```

The command order is PostgreSQL 17 client gate and evidence capture, read-only preflight, remote `pg_dump`, `pg_restore --list` archive validation, one import transaction containing the mandatory postconditions before `COMMIT`, then an optional second read-only visibility verifier. The importer cannot enter the transaction unless the new archive is readable and independently contains table-data entries for all six mutated tables:

- `country_catalog`
- `city_catalog`
- `city_aliases`
- `catalog_versions`
- `curated_country_catalog`
- `curated_destination_catalog`

Expected import JSON differs from preflight only by `"dryRun":false`. Verify the private artifact without exposing its contents:

```sh
test "$(stat -f '%Lp' "$BACKUP_PATH")" = 600
pg_restore --list "$BACKUP_PATH" > "$EVIDENCE_DIR/backup-contents.txt"
shasum -a 256 "$BACKUP_PATH" > "$EVIDENCE_DIR/backup.sha256"
```

Review `backup-contents.txt` and require entries for all six tables. Also retain both PostgreSQL 17 client evidence JSON files. The import transaction requires 87 curated countries, 1,023 curated destinations, the current `curated` catalog version with the checked-in hash and counts, and no orphan curated destination, country, city, or alias references before commit. Any mandatory postcondition failure aborts and rolls back all import DML. The second read-only check confirms post-commit visibility but is not the atomicity gate.

## 5. Real authenticated RPC verification

Run both calls with the same authenticated token. Store response bodies only; headers and command traces can disclose credentials.

```sh
curl --silent --show-error --fail-with-body \
  "$SUPABASE_URL/rest/v1/rpc/list_curated_destination_countries" \
  -H "apikey: $SUPABASE_ANON_KEY" \
  -H "Authorization: Bearer $AUTHENTICATED_ACCESS_TOKEN" \
  -H 'Content-Type: application/json' \
  --data '{}' > "$EVIDENCE_DIR/countries.json"

curl --silent --show-error --fail-with-body \
  "$SUPABASE_URL/rest/v1/rpc/browse_curated_destinations" \
  -H "apikey: $SUPABASE_ANON_KEY" \
  -H "Authorization: Bearer $AUTHENTICATED_ACCESS_TOKEN" \
  -H 'Content-Type: application/json' \
  --data '{"p_country_iso2":"JP","p_query":"도쿄","p_limit":5}' \
  > "$EVIDENCE_DIR/browse-jp-tokyo.json"

bun -e 'const c=await Bun.file(process.argv[1]).json(); const b=await Bun.file(process.argv[2]).json(); if(c.length!==87||!b.some((x)=>x.country_iso2==="JP"&&x.default_currency==="JPY"))process.exit(1)' \
  "$EVIDENCE_DIR/countries.json" "$EVIDENCE_DIR/browse-jp-tokyo.json"
```

Require HTTP 200, exactly 87 countries, and a Tokyo result with `JP`/`JPY`. Treat `PGRST202` as schema-cache readiness failure as described above; treat every other failure as a release blocker. Record status, UTC time, commit, backup checksum, import JSON, and sanitized response bodies. Never record database URLs, API keys, bearer tokens, or shell history containing them.

## 6. Failure and recovery

- Failure before import starts: no catalog DML occurred. Preserve command stderr and either remove an incomplete zero-byte backup or retain it marked invalid.
- Import SQL or mandatory in-transaction postcondition failure: the transaction rolls back. Preserve the verified pre-import backup and diagnose before retrying with a new backup and client-evidence path.
- Optional post-commit visibility or authenticated RPC failure: stop the release and stop catalog-dependent traffic. Do not rerun blindly.
- Preferred content rollback: run the same reviewed importer with the previously approved pinned CSV pair; it creates another pre-change backup and applies the old manifest atomically.
- Dump restore: do **not** use `pg_restore --clean` directly against production because catalog rows can be referenced by personal-history tables. Restore the custom dump into an isolated recovery database with the same migrations, compare all six tables, then have the database owner execute a reviewed reconciliation transaction or approved PITR recovery. Preserve the failed-state dump separately. This is the exact safe restore path for the artifact; direct destructive table replacement is not approved by this runbook.

After evidence capture, clear secrets from the shell:

```sh
unset CURATED_CATALOG_PRODUCTION_DB_URL SUPABASE_ANON_KEY AUTHENTICATED_ACCESS_TOKEN
```

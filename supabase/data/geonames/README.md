# GeoNames global reference catalog

The production catalog is derived from the GeoNames dump dated 2026-09-11. The exact HTTPS URLs and measured SHA-256 digests are pinned in `manifest.json`. GeoNames data is licensed under Creative Commons Attribution 4.0; attribution must remain visible in product/legal notices as "Contains GeoNames data, available under CC BY 4.0."

## Coverage boundary

`cities500` contains settlements with population over 500 plus capitals and other populated places included by GeoNames. This snapshot has 252 country rows and 235,735 source city rows, exceeding the production gates of 240 countries and 100,000 cities. The assigned PostgreSQL tzdb lacks the newer `America/Coyhaique` name, so the manifest identifies the exact eight affected source rows and this replay imports 235,727 cities rather than remapping or broadly filtering their timezone. It is broad global settlement coverage, not every settlement. Smaller or unlisted destinations must use the explicit unresolved/manual confirmation flow; they must never be silently promoted to catalog cities or assigned an inferred timezone.

## Reproducible import

Download each manifest URL without transforming the bytes into one directory, then run:

```sh
MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/trip-supabase-st_01a08f6f \
  bun supabase/scripts/import_global_reference_catalog.ts \
  --input-dir /tmp/trip-geonames-2026-09-11 \
  --manifest supabase/data/geonames/manifest.json \
  --local-only
```

The importer verifies every digest before parsing, validates country, admin1, IANA timezone, currency, duplicate, malformed TSV, and orphan-alias integrity, and commits staging/upsert/version changes in one PostgreSQL transaction. Reimport is idempotent. Deterministic UUIDv5 identities preserve city IDs; an old GeoNames city omitted by a later version is removed only when no destination snapshot references it. Google/manual verified rows are never modified.

Production execution requires all of `--project-ref REF`, `--confirm-project-ref REF`, and `SUPABASE_DB_URL`; `--local-only` rejects a project ref. Roll back catalog content by importing the previously approved manifest, not by dropping catalog tables.

Migration 001 returns `personal_visit_count = 0`. Migration 005 must replace only the body of `public.browse_destination_cities(text,text,bigint,uuid,integer)` and join owner-only visit rows using `auth.uid()`, counting distinct journeys per city. Its argument and result signature is the stable extension hook.

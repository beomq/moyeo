import { z } from "../../../apps/web/node_modules/zod/index.js";
import type { MigrationScratchDatabase } from "./migration_scratch_support";

const TRIP_ID = "70000000-0000-4000-8000-000000000100";
const CREATOR_ID = "70000000-0000-4000-8000-0000000000a1";
const OTHER_ID = "70000000-0000-4000-8000-0000000000a2";
const RECEIPT_ID = "70000000-0000-4000-8000-0000000000b1";
const expenseIds = [
	"70000000-0000-4000-8000-000000000001",
	"70000000-0000-4000-8000-000000000002",
	"70000000-0000-4000-8000-000000000003",
	"70000000-0000-4000-8000-000000000004",
	"70000000-0000-4000-8000-000000000005",
	"70000000-0000-4000-8000-000000000006",
	"70000000-0000-4000-8000-000000000007",
	"70000000-0000-4000-8000-000000000008",
	"70000000-0000-4000-8000-000000000009",
] as const;

const expenseResultSchema = z
	.object({
		expenseId: z.string().uuid(),
		createdBy: z.string().uuid(),
		visibility: z.enum(["trip", "private"]),
	})
	.strict();
const redactedTupleSchema = z
	.object({
		expenseId: z.string().uuid(),
		tripId: z.string().uuid(),
		reasonCode: z.string().min(1),
		classifiedVisibility: z.enum(["trip", "private"]),
	})
	.strict();
const migrationResultSchema = z
	.object({
		migrationCompleted: z.boolean(),
		expenses: z.array(expenseResultSchema),
		auditColumns: z.array(z.string()),
		audit: z.array(redactedTupleSchema),
		reviewColumns: z.array(z.string()),
		review: z.array(redactedTupleSchema),
	})
	.strict();

const REDACTED_COLUMNS = [
	"id",
	"expense_id",
	"trip_id",
	"reason_code",
	"classified_visibility",
	"created_at",
] as const;

export const EXPECTED_EXPENSES = [
	{ expenseId: expenseIds[0], createdBy: CREATOR_ID, visibility: "private" },
	{ expenseId: expenseIds[1], createdBy: CREATOR_ID, visibility: "trip" },
	{ expenseId: expenseIds[2], createdBy: CREATOR_ID, visibility: "trip" },
	{ expenseId: expenseIds[3], createdBy: CREATOR_ID, visibility: "trip" },
	{ expenseId: expenseIds[4], createdBy: CREATOR_ID, visibility: "trip" },
	{ expenseId: expenseIds[5], createdBy: CREATOR_ID, visibility: "trip" },
	{ expenseId: expenseIds[6], createdBy: CREATOR_ID, visibility: "trip" },
	{ expenseId: expenseIds[7], createdBy: CREATOR_ID, visibility: "trip" },
	{ expenseId: expenseIds[8], createdBy: CREATOR_ID, visibility: "trip" },
] as const;

export const EXPECTED_AUDIT = [
	{
		expenseId: expenseIds[0],
		tripId: TRIP_ID,
		reasonCode: "explicit_mobile_private",
		classifiedVisibility: "private",
	},
	{
		expenseId: expenseIds[1],
		tripId: TRIP_ID,
		reasonCode: "web_individual_trip_visible",
		classifiedVisibility: "trip",
	},
	{
		expenseId: expenseIds[2],
		tripId: TRIP_ID,
		reasonCode: "private_marker_conflict",
		classifiedVisibility: "trip",
	},
	{
		expenseId: expenseIds[3],
		tripId: TRIP_ID,
		reasonCode: "malformed_memo",
		classifiedVisibility: "trip",
	},
	{
		expenseId: expenseIds[4],
		tripId: TRIP_ID,
		reasonCode: "ambiguous_legacy",
		classifiedVisibility: "trip",
	},
	{
		expenseId: expenseIds[5],
		tripId: TRIP_ID,
		reasonCode: "private_marker_conflict",
		classifiedVisibility: "trip",
	},
	{
		expenseId: expenseIds[6],
		tripId: TRIP_ID,
		reasonCode: "private_marker_conflict",
		classifiedVisibility: "trip",
	},
	{
		expenseId: expenseIds[7],
		tripId: TRIP_ID,
		reasonCode: "private_marker_conflict",
		classifiedVisibility: "trip",
	},
	{
		expenseId: expenseIds[8],
		tripId: TRIP_ID,
		reasonCode: "private_marker_conflict",
		classifiedVisibility: "trip",
	},
] as const;

export const EXPECTED_REVIEW = EXPECTED_AUDIT.slice(2);
export const EXPECTED_REDACTED_COLUMNS = REDACTED_COLUMNS;

const SEED_SQL = `
begin;
insert into auth.users (id, email) values
  ('${CREATOR_ID}', 'creator@example.invalid'),
  ('${OTHER_ID}', 'other@example.invalid');
insert into public.trips (
  id, title, start_date, end_date, base_currency, created_by
) values (
  '${TRIP_ID}', 'backfill-fixture', date '2026-01-01', date '2026-01-02', 'KRW', '${CREATOR_ID}'
);
insert into public.receipts (id, trip_id, image_url, created_by)
values (
  '${RECEIPT_ID}', '${TRIP_ID}',
  'trips/${TRIP_ID}/receipts/${RECEIPT_ID}/receipt.jpg', '${CREATOR_ID}'
);
insert into public.expenses (
  id, trip_id, title, total_amount, currency, fx_rate, paid_by,
  split_type, expense_date, created_by, usage_type, memo, receipt_id
) values
  (
    '${expenseIds[0]}', '${TRIP_ID}', 'backfill-private', 1, 'KRW', 1, '${CREATOR_ID}',
    'equal', date '2026-01-01', '${CREATOR_ID}', 'private',
    '{"payerType":"individual","usageType":"private","paymentType":"private","isDeposit":false,"isRequest":false}',
    '${RECEIPT_ID}'
  ),
  (
    '${expenseIds[1]}', '${TRIP_ID}', 'backfill-web', 1, 'KRW', 1, '${CREATOR_ID}',
    'equal', date '2026-01-01', '${CREATOR_ID}', 'individual', '{}', null
  ),
  (
    '${expenseIds[2]}', '${TRIP_ID}', 'backfill-conflict', 1, 'KRW', 1,
    '${OTHER_ID}', 'equal', date '2026-01-01',
    '${CREATOR_ID}', 'individual', '{"usageType":"private","payerType":"shared"}', null
  ),
  (
    '${expenseIds[3]}', '${TRIP_ID}', 'backfill-malformed', 1, 'KRW', 1, '${CREATOR_ID}',
    'equal', date '2026-01-01', '${CREATOR_ID}', 'individual', '{', null
  ),
  (
    '${expenseIds[4]}', '${TRIP_ID}', 'backfill-ambiguous', 1, 'KRW', 1, '${CREATOR_ID}',
    'equal', date '2026-01-01', '${CREATOR_ID}', 'private', '{"legacy":"unknown"}', null
  ),
  (
    '${expenseIds[5]}', '${TRIP_ID}', 'backfill-deposit', 1, 'KRW', 1, '${CREATOR_ID}',
    'equal', date '2026-01-01', '${CREATOR_ID}', 'private',
    '{"usageType":"private","paymentType":"private","isDeposit":true}', null
  ),
  (
    '${expenseIds[6]}', '${TRIP_ID}', 'backfill-request', 1, 'KRW', 1, '${CREATOR_ID}',
    'equal', date '2026-01-01', '${CREATOR_ID}', 'private',
    '{"usageType":"private","paymentType":"private","isRequest":true}', null
  ),
  (
    '${expenseIds[7]}', '${TRIP_ID}', 'backfill-common', 1, 'KRW', 1, '${CREATOR_ID}',
    'equal', date '2026-01-01', '${CREATOR_ID}', 'private',
    '{"usageType":"private","paymentType":"private","payerType":"common"}', null
  ),
  (
    '${expenseIds[8]}', '${TRIP_ID}', 'backfill-child', 1, 'KRW', 1, '${CREATOR_ID}',
    'equal', date '2026-01-01', '${CREATOR_ID}', 'private',
    '{"usageType":"private","paymentType":"private","isDeposit":false}', null
  );
update public.receipts set expense_id = '${expenseIds[0]}' where id = '${RECEIPT_ID}';
insert into public.expense_participants (expense_id, user_id, amount)
values ('${expenseIds[8]}', '${CREATOR_ID}', 1);
commit;
`;

const INSPECTION_SQL = `
select jsonb_build_object(
  'migrationCompleted', (
    select count(*) = 1 from private.expense_privacy_backfill_runs
    where migration_version = '202607140001' and completed_at is not null
  ),
  'expenses', coalesce((
    select jsonb_agg(jsonb_build_object(
      'expenseId', id, 'createdBy', created_by, 'visibility', visibility
    ) order by id)
    from public.expenses where id between '${expenseIds[0]}' and '${expenseIds[8]}'
  ), '[]'::jsonb),
  'auditColumns', (
    select jsonb_agg(column_name order by ordinal_position)
    from information_schema.columns
    where table_schema = 'private' and table_name = 'expense_privacy_audit'
  ),
  'audit', coalesce((
    select jsonb_agg(jsonb_build_object(
      'expenseId', expense_id, 'tripId', trip_id, 'reasonCode', reason_code,
      'classifiedVisibility', classified_visibility
    ) order by expense_id)
    from private.expense_privacy_audit
    where expense_id between '${expenseIds[0]}' and '${expenseIds[8]}'
  ), '[]'::jsonb),
  'reviewColumns', (
    select jsonb_agg(column_name order by ordinal_position)
    from information_schema.columns
    where table_schema = 'private' and table_name = 'expense_privacy_review'
  ),
  'review', coalesce((
    select jsonb_agg(jsonb_build_object(
      'expenseId', expense_id, 'tripId', trip_id, 'reasonCode', reason_code,
      'classifiedVisibility', classified_visibility
    ) order by expense_id)
    from private.expense_privacy_review
    where expense_id between '${expenseIds[0]}' and '${expenseIds[8]}'
  ), '[]'::jsonb)
);
`;

export type MigrationBackfillResult = z.infer<typeof migrationResultSchema>;

export function seedLegacyBackfillFixture(
	scratch: MigrationScratchDatabase,
): void {
	scratch.executeFixture(SEED_SQL);
}

export function inspectMigrationBackfill(
	scratch: MigrationScratchDatabase,
): MigrationBackfillResult {
	return migrationResultSchema.parse(
		JSON.parse(scratch.inspect(INSPECTION_SQL)),
	);
}

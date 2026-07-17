import { z } from "../../../apps/web/node_modules/zod/index.js";
import type { MigrationScratchDatabase } from "./migration_scratch_support";

const TRIP_ID = "71000000-0000-4000-8000-000000000100";
const OTHER_TRIP_ID = "71000000-0000-4000-8000-000000000200";
const CREATOR_ID = "71000000-0000-4000-8000-0000000000a1";
const MEMBER_ID = "71000000-0000-4000-8000-0000000000a2";
const expenseIds = {
	legacy: "71000000-0000-4000-8000-000000000001",
	canonical: "71000000-0000-4000-8000-000000000002",
	crossTrip: "71000000-0000-4000-8000-000000000003",
	conflict: "71000000-0000-4000-8000-000000000004",
	conflictTarget: "71000000-0000-4000-8000-000000000005",
	unsafePath: "71000000-0000-4000-8000-000000000006",
} as const;
const receiptIds = {
	legacy: "71000000-0000-4000-8000-0000000000b1",
	canonical: "71000000-0000-4000-8000-0000000000b2",
	unlinked: "71000000-0000-4000-8000-0000000000b3",
	crossTrip: "71000000-0000-4000-8000-0000000000b4",
	conflict: "71000000-0000-4000-8000-0000000000b5",
	unsafePath: "71000000-0000-4000-8000-0000000000b6",
} as const;
const canonicalPath = (receiptId: string): string =>
	`trips/${TRIP_ID}/receipts/${receiptId}/receipt.jpg`;

const receiptTupleSchema = z.object({
	id: z.string().uuid(),
	expenseId: z.string().uuid().nullable(),
});
const reviewTupleSchema = z.object({
	expenseId: z.string().uuid(),
	reasonCode: z.string(),
	visibility: z.enum(["trip", "private"]),
});
const receiptMigrationCatalogSchema = z.object({
	receipts: z.array(receiptTupleSchema),
	review: z.array(reviewTupleSchema),
});
const receiptAccessSchema = z.object({
	memberCanReadLinkedReceipt: z.boolean(),
	memberCanReadUnlinkedReceipt: z.boolean(),
	memberCanReadUnsafeReceipt: z.boolean(),
});
export type MigrationReceiptResult = z.infer<
	typeof receiptMigrationCatalogSchema
> &
	z.infer<typeof receiptAccessSchema>;

const expenseRows = Object.values(expenseIds)
	.map(
		(id) => `
  ('${id}', '${TRIP_ID}', 'receipt-fixture', 1, 'KRW', 1, '${CREATOR_ID}',
   'equal', date '2026-01-01', '${CREATOR_ID}', 'individual', '{}')`,
	)
	.join(",");

const SEED_SQL = `
begin;
insert into auth.users (id, email) values
  ('${CREATOR_ID}', 'creator@example.invalid'),
  ('${MEMBER_ID}', 'member@example.invalid');
insert into public.trips (id, title, start_date, end_date, created_by) values
  ('${TRIP_ID}', 'receipt-fixture', date '2026-01-01', date '2026-01-02', '${CREATOR_ID}'),
  ('${OTHER_TRIP_ID}', 'receipt-fixture-other', date '2026-01-01', date '2026-01-02', '${CREATOR_ID}');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('${TRIP_ID}', '${CREATOR_ID}', 'owner', 'accepted', now()),
  ('${TRIP_ID}', '${MEMBER_ID}', 'viewer', 'accepted', now());
insert into public.expenses (
  id, trip_id, title, total_amount, currency, fx_rate, paid_by,
  split_type, expense_date, created_by, usage_type, memo
) values ${expenseRows};
insert into public.receipts (id, trip_id, expense_id, image_url, created_by) values
  ('${receiptIds.legacy}', '${TRIP_ID}', null,
   'trips/${TRIP_ID}/receipts/${receiptIds.legacy}.jpg', '${CREATOR_ID}'),
  ('${receiptIds.canonical}', '${TRIP_ID}', '${expenseIds.canonical}',
   '${canonicalPath(receiptIds.canonical)}', '${CREATOR_ID}'),
  ('${receiptIds.unlinked}', '${TRIP_ID}', null,
   'trips/${TRIP_ID}/receipts/${receiptIds.unlinked}.jpg', '${CREATOR_ID}'),
  ('${receiptIds.crossTrip}', '${OTHER_TRIP_ID}', null,
   'trips/${OTHER_TRIP_ID}/receipts/${receiptIds.crossTrip}.jpg', '${CREATOR_ID}'),
  ('${receiptIds.conflict}', '${TRIP_ID}', '${expenseIds.conflictTarget}',
   'trips/${TRIP_ID}/receipts/${receiptIds.conflict}.jpg', '${CREATOR_ID}'),
  ('${receiptIds.unsafePath}', '${TRIP_ID}', null,
   'trips/${OTHER_TRIP_ID}/receipts/${receiptIds.unsafePath}.jpg', '${CREATOR_ID}');
update public.expenses set receipt_id = '${receiptIds.legacy}' where id = '${expenseIds.legacy}';
update public.expenses set receipt_id = '${receiptIds.canonical}' where id = '${expenseIds.canonical}';
update public.expenses set receipt_id = '${receiptIds.crossTrip}' where id = '${expenseIds.crossTrip}';
update public.expenses set receipt_id = '${receiptIds.conflict}' where id = '${expenseIds.conflict}';
update public.expenses set receipt_id = '${receiptIds.unsafePath}' where id = '${expenseIds.unsafePath}';
insert into storage.objects (bucket_id, name, owner) values
  ('trip-assets', 'trips/${TRIP_ID}/receipts/${receiptIds.legacy}.jpg', '${CREATOR_ID}'),
  ('trip-assets', '${canonicalPath(receiptIds.canonical)}', '${CREATOR_ID}'),
  ('trip-assets', 'trips/${TRIP_ID}/receipts/${receiptIds.unlinked}.jpg', '${CREATOR_ID}');
commit;
`;

const INSPECTION_SQL = `
select jsonb_build_object(
  'receipts', (select jsonb_agg(jsonb_build_object(
    'id', id, 'expenseId', expense_id
  ) order by id) from public.receipts where id between '${receiptIds.legacy}' and '${receiptIds.unsafePath}'),
  'review', coalesce((select jsonb_agg(jsonb_build_object(
    'expenseId', review.expense_id, 'reasonCode', review.reason_code,
    'visibility', review.classified_visibility
  ) order by review.expense_id) from private.expense_privacy_review review
    where review.expense_id in (
      '${expenseIds.crossTrip}', '${expenseIds.conflict}', '${expenseIds.unsafePath}'
    )), '[]'::jsonb)
);
`;

const ACCESS_SQL = `
begin;
set local role authenticated;
set local request.jwt.claim.sub = '${MEMBER_ID}';
select jsonb_build_object(
  'memberCanReadLinkedReceipt', exists (
    select 1 from public.receipts where id = '${receiptIds.legacy}'
  ),
  'memberCanReadUnlinkedReceipt', exists (
    select 1 from public.receipts where id = '${receiptIds.unlinked}'
  ),
  'memberCanReadUnsafeReceipt', exists (
    select 1 from public.receipts where id = '${receiptIds.unsafePath}'
  )
);
rollback;
`;

export const EXPECTED_RECEIPTS = [
	{
		id: receiptIds.legacy,
		expenseId: expenseIds.legacy,
	},
	{
		id: receiptIds.canonical,
		expenseId: expenseIds.canonical,
	},
	{
		id: receiptIds.unlinked,
		expenseId: null,
	},
	{
		id: receiptIds.crossTrip,
		expenseId: null,
	},
	{
		id: receiptIds.conflict,
		expenseId: expenseIds.conflictTarget,
	},
	{
		id: receiptIds.unsafePath,
		expenseId: null,
	},
] as const;
export const EXPECTED_RECEIPT_REVIEW = [
	{
		expenseId: expenseIds.crossTrip,
		reasonCode: "ambiguous_legacy",
		visibility: "trip",
	},
	{
		expenseId: expenseIds.conflict,
		reasonCode: "ambiguous_legacy",
		visibility: "trip",
	},
	{
		expenseId: expenseIds.unsafePath,
		reasonCode: "ambiguous_legacy",
		visibility: "trip",
	},
] as const;

export function seedLegacyReceiptFixture(
	scratch: MigrationScratchDatabase,
): void {
	scratch.executeFixture(SEED_SQL);
}

export function inspectReceiptMigration(
	scratch: MigrationScratchDatabase,
): MigrationReceiptResult {
	const catalog = receiptMigrationCatalogSchema.parse(
		JSON.parse(scratch.inspect(INSPECTION_SQL)),
	);
	const access = receiptAccessSchema.parse(
		JSON.parse(scratch.inspect(ACCESS_SQL)),
	);
	return { ...catalog, ...access };
}

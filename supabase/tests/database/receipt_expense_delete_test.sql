begin;

insert into auth.users (id, email) values
  ('68000000-0000-4000-8000-000000000001', 'receipt-author@example.invalid'),
  ('68000000-0000-4000-8000-000000000002', 'receipt-editor@example.invalid');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('68000000-0000-4000-8000-000000000101', 'receipt fixture', date '2026-01-01', date '2026-01-02', 'KRW', '68000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('68000000-0000-4000-8000-000000000101', '68000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('68000000-0000-4000-8000-000000000101', '68000000-0000-4000-8000-000000000002', 'editor', 'accepted', now());

create function pg_temp.reached(p_statement text) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute p_statement;
  get diagnostics n = row_count;
  return n;
end;
$$;

select plan(12);

set local role authenticated;
select set_config('request.jwt.claim.sub', '68000000-0000-4000-8000-000000000001', true);
insert into public.receipts (id, trip_id, image_url, created_by)
select id, '68000000-0000-4000-8000-000000000101', 'trips/68000000-0000-4000-8000-000000000101/receipts/' || id || '/a.jpg', '68000000-0000-4000-8000-000000000001'
from unnest(array['68000000-0000-4000-8000-000000000301', '68000000-0000-4000-8000-000000000302', '68000000-0000-4000-8000-000000000303']::uuid[]) receipt(id);
insert into public.expenses (id, trip_id, title, total_amount, currency, fx_rate, paid_by, expense_date, created_by, receipt_id, usage_type, visibility, memo) values
  ('68000000-0000-4000-8000-000000000201', '68000000-0000-4000-8000-000000000101', 'shared', 100, 'KRW', 1, '68000000-0000-4000-8000-000000000001', date '2026-01-01', '68000000-0000-4000-8000-000000000001', '68000000-0000-4000-8000-000000000301', 'shared', 'trip', '{}'),
  ('68000000-0000-4000-8000-000000000202', '68000000-0000-4000-8000-000000000101', 'private', 100, 'KRW', 1, '68000000-0000-4000-8000-000000000001', date '2026-01-01', '68000000-0000-4000-8000-000000000001', '68000000-0000-4000-8000-000000000302', 'individual', 'private', '{}');
select is((select count(*) from public.receipts where expense_id is not null), 2::bigint, 'creating an expense links its receipt');

-- The private expense does not exist in the eyes of the other editor.
select set_config('request.jwt.claim.sub', '68000000-0000-4000-8000-000000000002', true);
select is((select count(*) from public.expenses where visibility = 'private'), 0::bigint, 'the other editor does not see the private expense');
select is(pg_temp.reached($$update public.receipts set expense_id = null where id = '68000000-0000-4000-8000-000000000302'$$), 0::bigint, 'another editor cannot unlink a receipt of an expense hidden from them');
select is(pg_temp.reached('update public.receipts set expense_id = null'), 0::bigint, 'nor with a statement that names no column');

select set_config('request.jwt.claim.sub', '68000000-0000-4000-8000-000000000001', true);
select throws_ok($$update public.receipts set expense_id = null where id = '68000000-0000-4000-8000-000000000301'$$, '42501', null, 'the author cannot unlink a receipt while its expense exists');
select throws_ok('update public.receipts set expense_id = null', '42501', null, 'nor with a statement that names no column as the author');
select throws_ok($$update public.receipts set expense_id = null, image_url = 'x' where id = '68000000-0000-4000-8000-000000000303'$$, '42501', null, 'a receipt without an expense cannot be rewritten through its link');

select lives_ok($$delete from public.expenses where id = '68000000-0000-4000-8000-000000000201'$$, 'an expense with a receipt can be deleted');
select lives_ok($$delete from public.expenses where id = '68000000-0000-4000-8000-000000000202'$$, 'a private expense with a receipt can be deleted');
select is((select count(*) from public.expenses), 0::bigint, 'both expenses are gone');
select results_eq('select expense_id, image_url from public.receipts order by id',
  $$select null::uuid, 'trips/68000000-0000-4000-8000-000000000101/receipts/68000000-0000-4000-8000-00000000030' || n || '/a.jpg' from generate_series(1, 3) n$$,
  'the receipts stay as they were, unlinked');
select set_config('request.jwt.claim.sub', '68000000-0000-4000-8000-000000000002', true);
select is((select count(*) from public.receipts), 0::bigint, 'an unlinked receipt is visible to its author only');

select * from finish();
rollback;

begin;

select plan(8);

select has_table('public', 'expenses', 'expenses catalog baseline exists');
select has_column('public', 'expenses', 'usage_type', 'legacy expense usage boundary exists');
select has_table('storage', 'objects', 'storage object catalog baseline exists');
select ok(
  (select relrowsecurity from pg_catalog.pg_class where oid = 'public.expenses'::regclass),
  'expenses row-level security is enabled'
);
select ok(
  (select count(*) = 4 from pg_catalog.pg_policies where schemaname = 'public' and tablename = 'expenses'),
  'the pre-privacy expense policy catalog is explicit'
);
select has_table('public', 'expense_participants', 'expense participant baseline exists');
select has_table('public', 'receipts', 'receipt baseline exists');
select ok(
  exists (
    select 1
    from storage.buckets
    where id = 'trip-assets' and not public
  ),
  'trip-assets remains a private local bucket'
);

select * from finish();
rollback;

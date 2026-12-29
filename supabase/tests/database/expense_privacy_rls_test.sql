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
  (select array_agg(policyname::text order by policyname) from pg_catalog.pg_policies
    where schemaname = 'public' and tablename = 'expenses'
      and roles && array['public','anon','authenticated']::name[])
    = array['expenses_delete_canonical','expenses_insert_canonical',
            'expenses_select_canonical','expenses_update_canonical'],
  'only the four canonical expense policies apply directly to clients'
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

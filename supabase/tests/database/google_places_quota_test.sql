begin;

insert into auth.users (id, email) values
  ('51000000-0000-4000-8000-000000000001', 'places-quota@example.invalid');

select plan(14);

select has_table('public', 'google_places_quota', 'quota storage exists');
select has_function(
  'public',
  'consume_google_places_quota',
  array['text'],
  'atomic quota RPC exists'
);
select function_returns(
  'public',
  'consume_google_places_quota',
  array['text'],
  'boolean',
  'quota RPC returns a decision'
);
select function_privs_are(
  'public',
  'consume_google_places_quota',
  array['text'],
  'authenticated',
  array['EXECUTE'],
  'authenticated users can consume quota'
);
select function_privs_are(
  'public',
  'consume_google_places_quota',
  array['text'],
  'anon',
  array[]::text[],
  'anonymous users cannot invoke quota RPC'
);
select table_privs_are(
  'public',
  'google_places_quota',
  'authenticated',
  array[]::text[],
  'clients cannot access quota storage directly'
);
select is(
  (select relrowsecurity from pg_class where oid = 'public.google_places_quota'::regclass),
  true,
  'quota storage has row security enabled'
);
select throws_ok(
  $$select public.consume_google_places_quota('search')$$,
  'P0001',
  'not_authenticated',
  'quota RPC requires auth.uid()'
);

set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '51000000-0000-4000-8000-000000000001',
  true
);
select is(
  (select count(*) from generate_series(1, 30) where public.consume_google_places_quota('search')),
  30::bigint,
  'the hourly search allowance is available exactly thirty times'
);
select is(
  public.consume_google_places_quota('search'),
  false,
  'the thirty-first search is rejected'
);
select is(
  (select count(*) from generate_series(1, 120) where public.consume_google_places_quota('photo')),
  120::bigint,
  'the hourly photo allowance is available exactly one hundred twenty times'
);
select is(
  public.consume_google_places_quota('photo'),
  false,
  'the one hundred twenty-first photo is rejected'
);
select throws_ok(
  $$select public.consume_google_places_quota('invalid')$$,
  'P0001',
  'quota_kind_invalid',
  'unknown quota kinds are rejected'
);
reset role;
select is(
  (select count(*) from public.google_places_quota where user_id = '51000000-0000-4000-8000-000000000001'),
  2::bigint,
  'quota storage remains bounded to one row per user and kind'
);

select * from finish();
rollback;

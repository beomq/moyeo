begin;

create or replace function public.account_owned_storage_paths(
  p_subject_id uuid
)
returns text[]
language sql
security definer
set search_path = pg_catalog, public
as $$
  select coalesce(array_agg(object.name order by object.name), array[]::text[])
  from storage.objects object
  where object.bucket_id = 'trip-assets'
    and object.owner_id = p_subject_id::text;
$$;

revoke all on function public.account_owned_storage_paths(uuid) from public, anon, authenticated;
grant execute on function public.account_owned_storage_paths(uuid) to service_role;

commit;

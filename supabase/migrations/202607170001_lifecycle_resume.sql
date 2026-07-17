begin;

create or replace function public.request_trip_deletion(
  p_trip_id uuid,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  job_id uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  if nullif(btrim(p_idempotency_key), '') is null then
    raise exception 'idempotency_key_required';
  end if;

  update private.trip_deletion_jobs
  set updated_at = now()
  where trip_id = p_trip_id
    and requested_by = auth.uid()
    and idempotency_key = p_idempotency_key
  returning id into job_id;
  if found then
    return job_id;
  end if;

  if public.trip_role(p_trip_id) is distinct from 'owner' then
    raise exception 'trip_deletion_owner_required';
  end if;

  insert into private.trip_deletion_jobs (trip_id, requested_by, idempotency_key)
  values (p_trip_id, auth.uid(), p_idempotency_key)
  on conflict (trip_id, requested_by, idempotency_key)
  do update set updated_at = now()
  returning id into job_id;
  return job_id;
end;
$$;

create or replace function private.request_account_erasure(p_subject_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  job_id uuid;
begin
  if p_subject_id is null then
    raise exception 'subject_required';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_subject_id::text, 0));

  select id into job_id
  from private.account_erasure_jobs
  where subject_id = p_subject_id
  order by created_at desc, id desc
  limit 1
  for update;
  if found then
    update private.account_erasure_jobs
    set updated_at = now()
    where id = job_id;
    return job_id;
  end if;

  insert into private.account_erasure_jobs (subject_id)
  values (p_subject_id)
  returning id into job_id;
  return job_id;
end;
$$;

revoke all on function public.request_trip_deletion(uuid, text) from public, anon;
grant execute on function public.request_trip_deletion(uuid, text) to authenticated;
revoke all on function private.request_account_erasure(uuid) from public, anon, authenticated;
grant execute on function private.request_account_erasure(uuid) to service_role;

commit;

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
  requester_id uuid := auth.uid();
  existing_job private.trip_deletion_jobs%rowtype;
begin
  if requester_id is null then
    raise exception 'not_authenticated';
  end if;
  if nullif(btrim(p_idempotency_key), '') is null then
    raise exception 'idempotency_key_required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      p_trip_id::text || ':' || requester_id::text || ':' || p_idempotency_key,
      0
    )
  );

  select job.* into existing_job
  from private.trip_deletion_jobs job
  where job.trip_id = p_trip_id
    and job.requested_by = requester_id
    and job.idempotency_key = p_idempotency_key
  for update;

  if found and (
    existing_job.status = 'completed'
    or (
      existing_job.status = 'running'
      and not exists (select 1 from public.trips trip where trip.id = p_trip_id)
    )
  ) then
    update private.trip_deletion_jobs
    set status = 'completed',
        updated_at = now()
    where id = existing_job.id;
    return existing_job.id;
  end if;

  perform 1
  from public.trips trip
  where trip.id = p_trip_id
  for key share;
  if not found then
    raise exception 'trip_deletion_owner_required';
  end if;

  perform 1
  from public.trip_members membership
  where membership.trip_id = p_trip_id
    and membership.user_id = requester_id
    and membership.role = 'owner'
    and membership.status = 'accepted'
  for update;
  if not found then
    raise exception 'trip_deletion_owner_required';
  end if;

  if existing_job.id is not null then
    update private.trip_deletion_jobs
    set updated_at = now()
    where id = existing_job.id;
    return existing_job.id;
  end if;

  insert into private.trip_deletion_jobs (trip_id, requested_by, idempotency_key)
  values (p_trip_id, requester_id, p_idempotency_key)
  returning id into existing_job.id;
  return existing_job.id;
end;
$$;

create or replace function public.claim_trip_deletion(
  p_trip_id uuid,
  p_idempotency_key text
)
returns table (job_id uuid, status text, claimed boolean)
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  requester_id uuid := auth.uid();
  existing_job private.trip_deletion_jobs%rowtype;
begin
  if requester_id is null then
    raise exception 'not_authenticated';
  end if;
  if nullif(btrim(p_idempotency_key), '') is null then
    raise exception 'idempotency_key_required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      p_trip_id::text || ':' || requester_id::text || ':' || p_idempotency_key,
      0
    )
  );

  select job.* into existing_job
  from private.trip_deletion_jobs job
  where job.trip_id = p_trip_id
    and job.requested_by = requester_id
    and job.idempotency_key = p_idempotency_key
  for update;

  if found and (
    existing_job.status = 'completed'
    or (
      existing_job.status = 'running'
      and not exists (select 1 from public.trips trip where trip.id = p_trip_id)
    )
  ) then
    update private.trip_deletion_jobs
    set status = 'completed',
        updated_at = now()
    where id = existing_job.id;
    return query select existing_job.id, 'completed'::text, false;
    return;
  end if;

  perform 1
  from public.trips trip
  where trip.id = p_trip_id
  for key share;
  if not found then
    raise exception 'trip_deletion_owner_required';
  end if;

  perform 1
  from public.trip_members membership
  where membership.trip_id = p_trip_id
    and membership.user_id = requester_id
    and membership.role = 'owner'
    and membership.status = 'accepted'
  for update;
  if not found then
    raise exception 'trip_deletion_owner_required';
  end if;

  if existing_job.id is null then
    insert into private.trip_deletion_jobs (
      trip_id,
      requested_by,
      idempotency_key,
      status
    ) values (
      p_trip_id,
      requester_id,
      p_idempotency_key,
      'running'
    )
    returning * into existing_job;
    return query select existing_job.id, 'running'::text, true;
    return;
  end if;

  if existing_job.status in ('pending', 'failed') then
    update private.trip_deletion_jobs
    set status = 'running',
        updated_at = now()
    where id = existing_job.id
      and status in ('pending', 'failed')
    returning * into existing_job;
    if found then
      return query select existing_job.id, 'running'::text, true;
      return;
    end if;
  end if;

  return query select existing_job.id, existing_job.status, false;
end;
$$;

create or replace function public.account_erasure_completed_by_capability(
  p_retry_capability_hash text
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  existing_job private.account_erasure_jobs%rowtype;
begin
  if p_retry_capability_hash !~ '^[0-9a-f]{64}$' then
    return false;
  end if;

  select job.* into existing_job
  from private.account_erasure_jobs job
  where job.retry_capability_hash = p_retry_capability_hash
  for update;
  if not found then
    return false;
  end if;
  if existing_job.status = 'completed' then
    return true;
  end if;
  if existing_job.status = 'running'
    and not exists (
      select 1 from auth.users user_row where user_row.id = existing_job.subject_id
    )
  then
    update private.account_erasure_jobs
    set status = 'completed',
        updated_at = now()
    where id = existing_job.id
      and status = 'running';
    return found;
  end if;
  return false;
end;
$$;

revoke all on function public.claim_trip_deletion(uuid, text) from public, anon, service_role;
grant execute on function public.claim_trip_deletion(uuid, text) to authenticated;
revoke all on function public.account_erasure_completed_by_capability(text) from public, anon, authenticated;
grant execute on function public.account_erasure_completed_by_capability(text) to service_role;

commit;

begin;

alter table private.account_erasure_jobs
  add column retry_capability_hash text;

alter table private.account_erasure_jobs
  add constraint account_erasure_jobs_retry_capability_hash_check
  check (
    retry_capability_hash is null
    or retry_capability_hash ~ '^[0-9a-f]{64}$'
  );

create unique index account_erasure_retry_capability_hash_idx
  on private.account_erasure_jobs (retry_capability_hash)
  where retry_capability_hash is not null;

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

  if found and existing_job.status = 'completed' then
    if not exists (select 1 from public.trips trip where trip.id = p_trip_id) then
      update private.trip_deletion_jobs
      set updated_at = now()
      where id = existing_job.id;
      return existing_job.id;
    end if;
    raise exception 'trip_deletion_terminal_conflict';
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

  if found and existing_job.status = 'completed' then
    if not exists (select 1 from public.trips trip where trip.id = p_trip_id) then
      return query select existing_job.id, 'completed'::text, false;
      return;
    end if;
    raise exception 'trip_deletion_terminal_conflict';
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

create or replace function public.write_trip_deletion_status(
  p_job_id uuid,
  p_status text
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if p_status not in ('running', 'completed', 'failed') then
    raise exception 'invalid_trip_deletion_status';
  end if;

  update private.trip_deletion_jobs
  set status = p_status,
      updated_at = now()
  where id = p_job_id
    and (
      (p_status = 'running' and status in ('pending', 'failed'))
      or (p_status = 'completed' and status = 'running')
      or (p_status = 'failed' and status = 'running')
    );
  return found;
end;
$$;

create or replace function private.request_account_erasure(
  p_subject_id uuid,
  p_retry_capability_hash text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  existing_job private.account_erasure_jobs%rowtype;
begin
  if p_subject_id is null then
    raise exception 'subject_required';
  end if;
  if p_retry_capability_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'retry_capability_required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_subject_id::text, 0)
  );

  select job.* into existing_job
  from private.account_erasure_jobs job
  where job.subject_id = p_subject_id
  order by job.created_at desc, job.id desc
  limit 1
  for update;

  if found then
    if existing_job.retry_capability_hash is null then
      update private.account_erasure_jobs
      set retry_capability_hash = p_retry_capability_hash,
          updated_at = now()
      where id = existing_job.id;
    elsif existing_job.retry_capability_hash = p_retry_capability_hash then
      update private.account_erasure_jobs
      set updated_at = now()
      where id = existing_job.id;
    else
      raise exception 'account_erasure_retry_capability_mismatch';
    end if;
    return existing_job.id;
  end if;

  insert into private.account_erasure_jobs (
    subject_id,
    retry_capability_hash
  ) values (
    p_subject_id,
    p_retry_capability_hash
  )
  returning id into existing_job.id;
  return existing_job.id;
end;
$$;

create or replace function public.request_account_erasure_service(
  p_subject_id uuid,
  p_retry_capability_hash text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  return private.request_account_erasure(
    p_subject_id,
    p_retry_capability_hash
  );
end;
$$;

create or replace function public.write_account_erasure_status(
  p_job_id uuid,
  p_status text
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if p_status not in ('running', 'failed', 'completed') then
    raise exception 'invalid_account_erasure_status';
  end if;

  update private.account_erasure_jobs
  set status = p_status,
      updated_at = now()
  where id = p_job_id
    and (
      (p_status = 'running' and status in ('pending', 'failed'))
      or (p_status in ('failed', 'completed') and status = 'running')
    );
  return found;
end;
$$;

create or replace function public.drain_account_erasure_queues(
  p_subject_id uuid,
  p_owned_trip_ids uuid[]
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  delete from private.trip_deletion_jobs
  where requested_by = p_subject_id
    or trip_id = any(coalesce(p_owned_trip_ids, array[]::uuid[]));
  return true;
end;
$$;

create or replace function public.account_erasure_queue_residue(
  p_subject_id uuid,
  p_owned_trip_ids uuid[]
)
returns boolean
language sql
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1
    from private.trip_deletion_jobs
    where requested_by = p_subject_id
      or trip_id = any(coalesce(p_owned_trip_ids, array[]::uuid[]))
  );
$$;

create or replace function public.reconcile_account_erasure_expenses(
  p_subject_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if p_subject_id is null then
    raise exception 'subject_required';
  end if;

  update public.expenses expense
  set paid_by = expense.created_by,
      updated_at = now()
  where expense.paid_by = p_subject_id
    and expense.created_by <> p_subject_id
    and expense.visibility = 'private';

  delete from public.expenses expense
  where expense.created_by = p_subject_id;

  delete from public.expenses expense
  where expense.paid_by = p_subject_id
    and expense.created_by <> p_subject_id
    and expense.visibility <> 'private';

  return true;
end;
$$;

create or replace function public.account_erasure_completed_by_capability(
  p_retry_capability_hash text
)
returns boolean
language sql
security definer
set search_path = pg_catalog, public
as $$
  select p_retry_capability_hash ~ '^[0-9a-f]{64}$'
    and exists (
      select 1
      from private.account_erasure_jobs job
      where job.retry_capability_hash = p_retry_capability_hash
        and job.status = 'completed'
    );
$$;

revoke all on function public.claim_trip_deletion(uuid, text) from public, anon, service_role;
grant execute on function public.claim_trip_deletion(uuid, text) to authenticated;

revoke all on function private.request_account_erasure(uuid, text) from public, anon, authenticated;
grant execute on function private.request_account_erasure(uuid, text) to service_role;
revoke all on function public.request_account_erasure_service(uuid, text) from public, anon, authenticated;
revoke all on function public.reconcile_account_erasure_expenses(uuid) from public, anon, authenticated;
revoke all on function public.account_erasure_completed_by_capability(text) from public, anon, authenticated;
grant execute on function public.request_account_erasure_service(uuid, text) to service_role;
grant execute on function public.reconcile_account_erasure_expenses(uuid) to service_role;
grant execute on function public.account_erasure_completed_by_capability(text) to service_role;

commit;

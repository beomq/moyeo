begin;

create or replace function public.read_trip_deletion_status(
  p_job_id uuid,
  p_trip_id uuid,
  p_requested_by uuid,
  p_idempotency_key text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  job_status text;
begin
  select status into job_status
  from private.trip_deletion_jobs
  where id = p_job_id
    and trip_id = p_trip_id
    and requested_by = p_requested_by
    and idempotency_key = p_idempotency_key;
  return job_status;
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
    and (p_status = 'completed' or status <> 'completed');
  return found;
end;
$$;

create or replace function public.request_account_erasure_service(
  p_subject_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  return private.request_account_erasure(p_subject_id);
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
  if p_status not in ('running', 'failed') then
    raise exception 'invalid_account_erasure_status';
  end if;
  update private.account_erasure_jobs
  set status = p_status,
      updated_at = now()
  where id = p_job_id;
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
  delete from private.account_erasure_jobs
  where subject_id = p_subject_id;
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
  ) or exists (
    select 1
    from private.account_erasure_jobs
    where subject_id = p_subject_id
  );
$$;

revoke all on function public.read_trip_deletion_status(uuid, uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.write_trip_deletion_status(uuid, text) from public, anon, authenticated;
revoke all on function public.request_account_erasure_service(uuid) from public, anon, authenticated;
revoke all on function public.write_account_erasure_status(uuid, text) from public, anon, authenticated;
revoke all on function public.drain_account_erasure_queues(uuid, uuid[]) from public, anon, authenticated;
revoke all on function public.account_erasure_queue_residue(uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.read_trip_deletion_status(uuid, uuid, uuid, text) to service_role;
grant execute on function public.write_trip_deletion_status(uuid, text) to service_role;
grant execute on function public.request_account_erasure_service(uuid) to service_role;
grant execute on function public.write_account_erasure_status(uuid, text) to service_role;
grant execute on function public.drain_account_erasure_queues(uuid, uuid[]) to service_role;
grant execute on function public.account_erasure_queue_residue(uuid, uuid[]) to service_role;

commit;

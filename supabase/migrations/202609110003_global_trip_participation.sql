begin;

create table public.stop_attendance (
  stop_id uuid not null references public.trip_stops(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null check (status in ('planned', 'attending', 'declined')),
  join_local_date date,
  join_local_time time,
  leave_local_date date,
  leave_local_time time,
  timezone text,
  updated_at timestamptz not null default now(),
  primary key (stop_id, user_id),
  constraint stop_attendance_boundary_shape check (
    (join_local_time is null or join_local_date is not null)
    and (leave_local_time is null or leave_local_date is not null)
    and (
      (
        join_local_date is null
        and join_local_time is null
        and leave_local_date is null
        and leave_local_time is null
        and timezone is null
      )
      or (
        (join_local_date is not null or leave_local_date is not null)
        and timezone is not null
      )
    )
  )
);

create index stop_attendance_user_idx
  on public.stop_attendance(user_id, stop_id);

create table public.schedule_attendance (
  schedule_id uuid not null references public.schedules(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null check (status in ('planned', 'attending', 'declined')),
  updated_at timestamptz not null default now(),
  primary key (schedule_id, user_id)
);

create index schedule_attendance_user_idx
  on public.schedule_attendance(user_id, schedule_id);

create function private.guard_stop_attendance_contract()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  join_instant timestamptz;
  leave_instant timestamptz;
begin
  if tg_op = 'UPDATE'
    and (
      new.stop_id is distinct from old.stop_id
      or new.user_id is distinct from old.user_id
    ) then
    raise exception 'stop_attendance_identity_immutable';
  end if;

  if new.timezone is not null
    and not private.itinerary_timezone_is_valid(new.timezone) then
    raise exception 'unknown_timezone';
  end if;

  if new.join_local_date is not null and new.join_local_time is not null then
    join_instant := (new.join_local_date + new.join_local_time) at time zone new.timezone;
    if (join_instant at time zone new.timezone)::date <> new.join_local_date
      or (join_instant at time zone new.timezone)::time <> new.join_local_time then
      raise exception 'stop_attendance_join_instant_invalid';
    end if;
  end if;

  if new.leave_local_date is not null and new.leave_local_time is not null then
    leave_instant := (new.leave_local_date + new.leave_local_time) at time zone new.timezone;
    if (leave_instant at time zone new.timezone)::date <> new.leave_local_date
      or (leave_instant at time zone new.timezone)::time <> new.leave_local_time then
      raise exception 'stop_attendance_leave_instant_invalid';
    end if;
  end if;

  if join_instant is not null
    and leave_instant is not null
    and leave_instant < join_instant then
    raise exception 'stop_attendance_leave_before_join';
  end if;

  new.updated_at := now();
  return new;
end;
$$;

create trigger stop_attendance_contract_guard
  before insert or update on public.stop_attendance
  for each row execute function private.guard_stop_attendance_contract();

create function private.guard_schedule_attendance_contract()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if tg_op = 'UPDATE'
    and (
      new.schedule_id is distinct from old.schedule_id
      or new.user_id is distinct from old.user_id
    ) then
    raise exception 'schedule_attendance_identity_immutable';
  end if;

  new.updated_at := now();
  return new;
end;
$$;

create trigger schedule_attendance_contract_guard
  before insert or update on public.schedule_attendance
  for each row execute function private.guard_schedule_attendance_contract();

alter table public.stop_attendance enable row level security;
alter table public.schedule_attendance enable row level security;

create policy stop_attendance_read_members
  on public.stop_attendance for select to authenticated
  using (
    exists (
      select 1
      from public.trip_stops stop
      where stop.id = stop_attendance.stop_id
        and public.is_trip_member(stop.trip_id)
    )
  );

create policy stop_attendance_insert_self
  on public.stop_attendance for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1
      from public.trip_stops stop
      where stop.id = stop_attendance.stop_id
        and public.is_trip_member(stop.trip_id)
    )
  );

create policy stop_attendance_update_self
  on public.stop_attendance for update to authenticated
  using (
    user_id = auth.uid()
    and exists (
      select 1
      from public.trip_stops stop
      where stop.id = stop_attendance.stop_id
        and public.is_trip_member(stop.trip_id)
    )
  )
  with check (
    user_id = auth.uid()
    and exists (
      select 1
      from public.trip_stops stop
      where stop.id = stop_attendance.stop_id
        and public.is_trip_member(stop.trip_id)
    )
  );

create policy stop_attendance_delete_self
  on public.stop_attendance for delete to authenticated
  using (
    user_id = auth.uid()
    and exists (
      select 1
      from public.trip_stops stop
      where stop.id = stop_attendance.stop_id
        and public.is_trip_member(stop.trip_id)
    )
  );

create policy schedule_attendance_read_members
  on public.schedule_attendance for select to authenticated
  using (
    exists (
      select 1
      from public.schedules schedule
      where schedule.id = schedule_attendance.schedule_id
        and public.is_trip_member(schedule.trip_id)
    )
  );

create policy schedule_attendance_insert_self
  on public.schedule_attendance for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1
      from public.schedules schedule
      where schedule.id = schedule_attendance.schedule_id
        and public.is_trip_member(schedule.trip_id)
    )
  );

create policy schedule_attendance_update_self
  on public.schedule_attendance for update to authenticated
  using (
    user_id = auth.uid()
    and exists (
      select 1
      from public.schedules schedule
      where schedule.id = schedule_attendance.schedule_id
        and public.is_trip_member(schedule.trip_id)
    )
  )
  with check (
    user_id = auth.uid()
    and exists (
      select 1
      from public.schedules schedule
      where schedule.id = schedule_attendance.schedule_id
        and public.is_trip_member(schedule.trip_id)
    )
  );

create policy schedule_attendance_delete_self
  on public.schedule_attendance for delete to authenticated
  using (
    user_id = auth.uid()
    and exists (
      select 1
      from public.schedules schedule
      where schedule.id = schedule_attendance.schedule_id
        and public.is_trip_member(schedule.trip_id)
    )
  );

create function public.set_my_stop_attendance(
  p_stop_id uuid,
  p_status text,
  p_join_local_date date,
  p_join_local_time time,
  p_leave_local_date date,
  p_leave_local_time time,
  p_timezone text
) returns public.stop_attendance
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  stop_trip_id uuid;
  result public.stop_attendance%rowtype;
begin
  if actor is null then
    raise exception 'not_authenticated';
  end if;
  if p_status is null or p_status not in ('planned', 'attending', 'declined') then
    raise exception 'stop_attendance_status_invalid';
  end if;

  select stop.trip_id into stop_trip_id
  from public.trip_stops stop
  where stop.id = p_stop_id;
  if not found then
    raise exception 'trip_stop_not_found';
  end if;

  perform 1
  from public.trips trip
  where trip.id = stop_trip_id
  for key share;
  if not found then
    raise exception 'trip_not_found';
  end if;

  perform 1
  from public.trip_stops stop
  where stop.id = p_stop_id
    and stop.trip_id = stop_trip_id
  for key share;
  if not found then
    raise exception 'trip_stop_not_found';
  end if;

  perform 1
  from public.trip_members member
  where member.trip_id = stop_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status
  for share;
  if not found then
    raise exception 'stop_attendance_write_forbidden';
  end if;

  insert into public.stop_attendance (
    stop_id,
    user_id,
    status,
    join_local_date,
    join_local_time,
    leave_local_date,
    leave_local_time,
    timezone
  ) values (
    p_stop_id,
    actor,
    p_status,
    p_join_local_date,
    p_join_local_time,
    p_leave_local_date,
    p_leave_local_time,
    p_timezone
  )
  on conflict (stop_id, user_id) do update
  set status = excluded.status,
      join_local_date = excluded.join_local_date,
      join_local_time = excluded.join_local_time,
      leave_local_date = excluded.leave_local_date,
      leave_local_time = excluded.leave_local_time,
      timezone = excluded.timezone
  returning * into result;

  return result;
end;
$$;

create function public.set_my_schedule_attendance(
  p_schedule_id uuid,
  p_status text
) returns public.schedule_attendance
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $$
declare
  actor uuid := auth.uid();
  schedule_trip_id uuid;
  result public.schedule_attendance%rowtype;
begin
  if actor is null then
    raise exception 'not_authenticated';
  end if;
  if p_status is null or p_status not in ('planned', 'attending', 'declined') then
    raise exception 'schedule_attendance_status_invalid';
  end if;

  select schedule.trip_id into schedule_trip_id
  from public.schedules schedule
  where schedule.id = p_schedule_id;
  if not found then
    raise exception 'schedule_not_found';
  end if;

  perform 1
  from public.trips trip
  where trip.id = schedule_trip_id
  for key share;
  if not found then
    raise exception 'trip_not_found';
  end if;

  perform 1
  from public.schedules schedule
  where schedule.id = p_schedule_id
    and schedule.trip_id = schedule_trip_id
  for key share;
  if not found then
    raise exception 'schedule_not_found';
  end if;

  perform 1
  from public.trip_members member
  where member.trip_id = schedule_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status
  for share;
  if not found then
    raise exception 'schedule_attendance_write_forbidden';
  end if;

  insert into public.schedule_attendance (schedule_id, user_id, status)
  values (p_schedule_id, actor, p_status)
  on conflict (schedule_id, user_id) do update
  set status = excluded.status
  returning * into result;

  return result;
end;
$$;

alter function public.set_my_stop_attendance(uuid,text,date,time,date,time,text)
  owner to postgres;
alter function public.set_my_schedule_attendance(uuid,text)
  owner to postgres;

revoke all on public.stop_attendance from public, anon, authenticated;
revoke all on public.schedule_attendance from public, anon, authenticated;
grant select, insert, update, delete on public.stop_attendance to authenticated;
grant select, insert, update, delete on public.schedule_attendance to authenticated;
grant all on public.stop_attendance to service_role;
grant all on public.schedule_attendance to service_role;

revoke all on function public.set_my_stop_attendance(uuid,text,date,time,date,time,text)
  from public, anon, service_role;
revoke all on function public.set_my_schedule_attendance(uuid,text)
  from public, anon, service_role;
grant execute on function public.set_my_stop_attendance(uuid,text,date,time,date,time,text)
  to authenticated;
grant execute on function public.set_my_schedule_attendance(uuid,text)
  to authenticated;

revoke all on function private.guard_stop_attendance_contract()
  from public, anon, authenticated;
revoke all on function private.guard_schedule_attendance_contract()
  from public, anon, authenticated;

commit;

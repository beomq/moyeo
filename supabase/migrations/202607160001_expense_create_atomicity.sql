begin;

create or replace function public.create_expense_with_participants(
  p_trip_id uuid,
  p_schedule_id uuid,
  p_title text,
  p_total_amount numeric,
  p_currency text,
  p_fx_rate numeric,
  p_paid_by uuid,
  p_expense_date date,
  p_memo text,
  p_usage_type text,
  p_participants jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  actor_role public.trip_role;
  participant_value jsonb;
  participant_user_id uuid;
  participant_amount numeric;
  participant_ids uuid[] := array[]::uuid[];
  memo_value jsonb;
  new_expense_id uuid;
begin
  if actor_id is null then
    raise exception 'not_authenticated';
  end if;

  actor_role := public.trip_role(p_trip_id);
  if actor_role is null or actor_role not in ('owner', 'editor') then
    raise exception 'expense_create_denied';
  end if;

  if p_schedule_id is not null then
    perform 1
    from public.schedules schedule
    where schedule.id = p_schedule_id and schedule.trip_id = p_trip_id;
    if not found then
      raise exception 'schedule_trip_mismatch';
    end if;
  end if;

  if p_usage_type is null or p_usage_type not in ('shared', 'individual') then
    raise exception 'expense_usage_type_invalid';
  end if;

  begin
    memo_value := coalesce(nullif(p_memo, ''), '{}')::jsonb;
  exception when others then
    raise exception 'expense_memo_invalid';
  end;
  if jsonb_typeof(memo_value) <> 'object' then
    raise exception 'expense_memo_invalid';
  end if;
  if lower(coalesce(memo_value ->> 'usageType', '')) = 'private'
    or lower(coalesce(memo_value ->> 'paymentType', '')) = 'private'
  then
    raise exception 'private_expense_marker_forbidden';
  end if;

  if p_participants is null or jsonb_typeof(p_participants) <> 'array' then
    raise exception 'expense_participants_invalid';
  end if;

  perform 1
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = p_paid_by
    and member.status = 'accepted';
  if not found then
    raise exception 'expense_payer_not_accepted_member';
  end if;

  for participant_value in select value from jsonb_array_elements(p_participants)
  loop
    if jsonb_typeof(participant_value) <> 'object'
      or not participant_value ?& array['user_id', 'amount', 'is_settled']
      or (select count(*) from jsonb_object_keys(participant_value)) <> 3
      or jsonb_typeof(participant_value -> 'user_id') <> 'string'
      or jsonb_typeof(participant_value -> 'amount') <> 'number'
      or jsonb_typeof(participant_value -> 'is_settled') <> 'boolean'
    then
      raise exception 'expense_participant_record_invalid';
    end if;

    begin
      participant_user_id := (participant_value ->> 'user_id')::uuid;
      participant_amount := (participant_value ->> 'amount')::numeric;
    exception when others then
      raise exception 'expense_participant_record_invalid';
    end;
    if participant_amount < 0 then
      raise exception 'expense_participant_amount_invalid';
    end if;
    if participant_user_id = any(participant_ids) then
      raise exception 'expense_participant_duplicate';
    end if;
    participant_ids := array_append(participant_ids, participant_user_id);
  end loop;

  for participant_user_id in
    select participant.user_id
    from unnest(participant_ids) as participant(user_id)
    order by participant.user_id
  loop
    perform 1
    from public.trip_members member
    where member.trip_id = p_trip_id
      and member.user_id = participant_user_id
      and member.status = 'accepted';
    if not found then
      raise exception 'expense_participant_not_accepted_member';
    end if;
  end loop;

  insert into public.expenses (
    trip_id,
    schedule_id,
    title,
    total_amount,
    currency,
    fx_rate,
    paid_by,
    split_type,
    expense_date,
    memo,
    usage_type,
    settlement_status,
    created_by,
    visibility
  ) values (
    p_trip_id,
    p_schedule_id,
    p_title,
    p_total_amount,
    p_currency,
    p_fx_rate,
    p_paid_by,
    'equal',
    p_expense_date,
    p_memo,
    p_usage_type,
    'unsplit',
    actor_id,
    'trip'
  ) returning id into new_expense_id;

  insert into public.expense_participants (
    expense_id,
    user_id,
    amount,
    is_settled
  )
  select
    new_expense_id,
    (participant.value ->> 'user_id')::uuid,
    (participant.value ->> 'amount')::numeric,
    (participant.value ->> 'is_settled')::boolean
  from jsonb_array_elements(p_participants) participant;

  return new_expense_id;
end;
$$;

create or replace function private.guard_expense_create_membership()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  perform 1
  from public.trip_members member
  where member.trip_id = new.trip_id
    and member.user_id = new.created_by
    and member.status = 'accepted'
  for key share;
  if not found then
    raise exception 'expense_creator_not_accepted_member';
  end if;

  perform 1
  from public.trip_members member
  where member.trip_id = new.trip_id
    and member.user_id = new.paid_by
    and member.status = 'accepted'
  for key share;
  if not found then
    raise exception 'expense_payer_not_accepted_member';
  end if;

  if new.schedule_id is not null then
    perform 1
    from public.schedules schedule
    where schedule.id = new.schedule_id and schedule.trip_id = new.trip_id
    for key share;
    if not found then
      raise exception 'schedule_trip_mismatch';
    end if;
  end if;
  return new;
end;
$$;

create trigger expense_z_create_membership_guard
before insert on public.expenses
for each row execute function private.guard_expense_create_membership();

create or replace function private.guard_expense_participant_membership()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  parent_trip_id uuid;
begin
  select expense.trip_id into parent_trip_id
  from public.expenses expense
  where expense.id = new.expense_id
  for key share;
  if not found then
    raise exception 'expense_parent_missing';
  end if;

  perform 1
  from public.trip_members member
  where member.trip_id = parent_trip_id
    and member.user_id = new.user_id
    and member.status = 'accepted'
  for key share;
  if not found then
    raise exception 'expense_participant_not_accepted_member';
  end if;
  return new;
end;
$$;

create trigger expense_participant_member_guard
before insert or update of expense_id, user_id on public.expense_participants
for each row execute function private.guard_expense_participant_membership();

revoke all on function private.guard_expense_create_membership() from public, anon, authenticated;
revoke all on function private.guard_expense_participant_membership() from public, anon, authenticated;

revoke all on function public.create_expense_with_participants(
  uuid, uuid, text, numeric, text, numeric, uuid, date, text, text, jsonb
) from public, anon;
grant execute on function public.create_expense_with_participants(
  uuid, uuid, text, numeric, text, numeric, uuid, date, text, text, jsonb
) to authenticated;

commit;

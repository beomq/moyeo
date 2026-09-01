begin;

drop policy if exists "notifications_insert_member" on public.notifications;
revoke insert on public.notifications from public, anon, authenticated;
grant all on public.notifications to service_role;

create table public.push_event_claims (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid not null references public.profiles(id) on delete cascade,
  trip_id uuid not null references public.trips(id) on delete cascade,
  event_type text not null check (
    event_type in ('member_join', 'deposit_request', 'settlement')
  ),
  entity_id uuid not null,
  dedupe_key text not null check (
    char_length(dedupe_key) between 1 and 80
    and dedupe_key ~ '^[A-Za-z0-9:_-]+$'
  ),
  created_at timestamptz not null default now(),
  unique (actor_id, trip_id, event_type, entity_id, dedupe_key)
);

create index push_event_claims_actor_trip_created_idx
  on public.push_event_claims (actor_id, trip_id, created_at desc);

alter table public.push_event_claims enable row level security;
revoke all on public.push_event_claims from public, anon, authenticated;
grant all on public.push_event_claims to service_role;

create or replace function public.claim_push_event(
  p_trip_id uuid,
  p_event_type text,
  p_entity_id uuid,
  p_dedupe_key text
)
returns table (
  recipient_id uuid,
  title text,
  body text,
  url text
)
language plpgsql
security definer
volatile
set search_path = pg_catalog, public
as $$
declare
  actor uuid := auth.uid();
  actor_role public.trip_role;
  actor_name text;
  expense_row public.expenses%rowtype;
  settlement_debtor uuid;
  event_title text;
  event_body text;
  event_url text;
  canonical_dedupe_key text;
  claim_created boolean;
begin
  if actor is null
    or p_event_type not in ('member_join', 'deposit_request', 'settlement')
    or char_length(p_dedupe_key) not between 1 and 80
    or p_dedupe_key !~ '^[A-Za-z0-9:_-]+$'
  then
    raise exception using errcode = '42501', message = 'push_event_denied';
  end if;

  select member.role
  into actor_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted';

  if actor_role is null then
    raise exception using errcode = '42501', message = 'push_event_denied';
  end if;

  select coalesce(profile.name, '여행자')
  into actor_name
  from public.profiles profile
  where profile.id = actor;

  case p_event_type
    when 'member_join' then
      if p_entity_id <> actor then
        raise exception using errcode = '42501', message = 'push_event_denied';
      end if;
      event_title := '새로운 멤버 합류 🎉';
      event_body := actor_name || '님이 여행 동행자로 합류하셨습니다!';
      event_url := '/trips/' || p_trip_id::text;
    when 'deposit_request' then
      if actor_role not in ('owner', 'editor') then
        raise exception using errcode = '42501', message = 'push_event_denied';
      end if;
      select expense.*
      into expense_row
      from public.expenses expense
      where expense.id = p_entity_id
        and expense.trip_id = p_trip_id
        and expense.created_by = actor;
      if expense_row.id is null then
        raise exception using errcode = '42501', message = 'push_event_denied';
      end if;
      event_title := '공금 회비 납부 요청 💰';
      event_body := actor_name || '님이 회비 '
        || round(expense_row.total_amount)::text || '원 납부를 요청했습니다: "'
        || expense_row.title || '"';
      event_url := '/trips/' || p_trip_id::text || '/expenses';
    when 'settlement' then
      select member.user_id
      into settlement_debtor
      from public.trip_members member
      where member.trip_id = p_trip_id
        and member.user_id = p_entity_id
        and member.status = 'accepted'
        and member.user_id <> actor;
      if settlement_debtor is null then
        raise exception using errcode = '42501', message = 'push_event_denied';
      end if;
      event_title := '여행 경비 정산 요청 💸';
      event_body := null;
      event_url := '/trips/' || p_trip_id::text || '/expenses';
    else
      raise exception using errcode = '42501', message = 'push_event_denied';
  end case;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(actor::text || ':' || p_trip_id::text, 0)
  );

  if (
    select count(*)
    from public.push_event_claims claim
    where claim.actor_id = actor
      and claim.trip_id = p_trip_id
      and claim.created_at >= now() - interval '1 minute'
  ) >= 10 then
    return;
  end if;

  insert into public.push_event_claims (
    actor_id, trip_id, event_type, entity_id, dedupe_key
  ) values (
    actor, p_trip_id, p_event_type, p_entity_id, p_dedupe_key
  )
  on conflict (actor_id, trip_id, event_type, entity_id, dedupe_key)
  do nothing
  returning true into claim_created;

  if coalesce(claim_created, false) is false then
    return;
  end if;

  canonical_dedupe_key := p_event_type || ':' || p_trip_id::text || ':'
    || p_entity_id::text || ':' || p_dedupe_key;

  if p_event_type = 'member_join' then
    return query
      with recipients as (
        select member.user_id
        from public.trip_members member
        where member.trip_id = p_trip_id
          and member.status = 'accepted'
          and member.user_id <> actor
      ), inserted as (
        insert into public.notifications (
          trip_id, user_id, type, title, body, url, dedupe_key
        )
        select p_trip_id, recipient.user_id, p_event_type, event_title,
          event_body, event_url, canonical_dedupe_key
        from recipients recipient
        on conflict (user_id, dedupe_key) do nothing
        returning user_id, notifications.title, notifications.body,
          notifications.url
      )
      select inserted.user_id, inserted.title, inserted.body, inserted.url
      from inserted;
  elsif p_event_type = 'deposit_request' then
    return query
      with recipients as (
        select member.user_id
        from public.trip_members member
        where member.trip_id = p_trip_id
          and member.user_id = expense_row.paid_by
          and member.status = 'accepted'
          and member.user_id <> actor
      ), inserted as (
        insert into public.notifications (
          trip_id, user_id, type, title, body, url, dedupe_key
        )
        select p_trip_id, recipient.user_id, p_event_type, event_title,
          event_body, event_url, canonical_dedupe_key
        from recipients recipient
        on conflict (user_id, dedupe_key) do nothing
        returning user_id, notifications.title, notifications.body,
          notifications.url
      )
      select inserted.user_id, inserted.title, inserted.body, inserted.url
      from inserted;
  else
    return query
      with recipients as (
        select participant.user_id, sum(participant.amount) as amount
        from public.expense_participants participant
        join public.expenses expense
          on expense.id = participant.expense_id
         and expense.trip_id = p_trip_id
         and expense.paid_by = actor
        join public.trip_members member
          on member.trip_id = p_trip_id
         and member.user_id = participant.user_id
         and member.status = 'accepted'
        where participant.user_id = settlement_debtor
          and not participant.is_settled
        group by participant.user_id
        having sum(participant.amount) > 0
      ), inserted as (
        insert into public.notifications (
          trip_id, user_id, type, title, body, url, dedupe_key
        )
        select p_trip_id, recipient.user_id, p_event_type, event_title,
          actor_name || '님이 정산 금액 '
            || round(recipient.amount)::text || '원 송금을 요청했습니다.',
          event_url, canonical_dedupe_key
        from recipients recipient
        on conflict (user_id, dedupe_key) do nothing
        returning user_id, notifications.title, notifications.body,
          notifications.url
      )
      select inserted.user_id, inserted.title, inserted.body, inserted.url
      from inserted;
  end if;
end;
$$;

alter function public.claim_push_event(uuid, text, uuid, text)
  owner to postgres;
revoke all on function public.claim_push_event(uuid, text, uuid, text)
  from public, anon, authenticated;
grant execute on function public.claim_push_event(uuid, text, uuid, text)
  to authenticated;

commit;

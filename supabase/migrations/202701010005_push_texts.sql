begin;

-- A sum for a sentence: thousands separators, the decimals of its currency and
-- the name the app gives that currency. Others keep their code in front.
create function private.money_text(p_amount numeric, p_currency text)
returns text
language sql
stable
set search_path = pg_catalog
as $$
  select case when sum.unit is null then p_currency || ' ' || sum.digits else sum.digits || sum.unit end
  from (
    select
      to_char(
        round(p_amount, currency.exponent),
        'FM999,999,999,999,999,999,999,990' || case when currency.exponent > 0
          then '.' || repeat('0', currency.exponent) else '' end
      ) as digits,
      case p_currency
        when 'KRW' then '원'
        when 'JPY' then '엔'
        when 'USD' then '달러'
        when 'EUR' then '유로'
        when 'CNY' then '위안'
        when 'TWD' then ' 대만 달러'
        when 'GBP' then '파운드'
      end as unit
    from (
      select coalesce((
        select catalog.exponent::integer from public.currency_catalog catalog where catalog.code = p_currency
      ), 2) as exponent
    ) currency
  ) sum;
$$;
revoke all on function private.money_text(numeric, text) from public, anon, authenticated, service_role;

-- Names and titles have no limit of their own, but the sender refuses a text of
-- more than 500 UTF-16 units. A name of 40 and a title of 150 characters keep
-- every text below that, also when each of them is an emoji.
create function private.short_text(p_text text, p_length integer)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  select case when char_length(p_text) > p_length then left(p_text, p_length - 1) || '…' else p_text end;
$$;
revoke all on function private.short_text(text, integer) from public, anon, authenticated, service_role;

-- The notification texts speak as the app does and write every sum in its own
-- currency. Until now a request for 24.50 US dollars read 25원. Who may send
-- what to whom is unchanged.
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

  select private.short_text(coalesce(profile.name, '여행 멤버'), 40)
  into actor_name
  from public.profiles profile
  where profile.id = actor;

  case p_event_type
    when 'member_join' then
      if p_entity_id <> actor then
        raise exception using errcode = '42501', message = 'push_event_denied';
      end if;
      event_title := '새 멤버 🎉';
      event_body := actor_name || '님이 여행에 참여했어요.';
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
      event_title := '회비 요청 💰';
      event_body := actor_name || '님이 회비를 보내 달라고 했어요: "'
        || private.short_text(expense_row.title, 150) || '" · '
        || private.money_text(expense_row.total_amount, expense_row.currency);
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
      event_title := '정산 요청 💸';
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
          actor_name || '님이 정산할 돈을 보내 달라고 했어요: '
            || private.money_text(recipient.amount, (
              select trip.base_currency from public.trips trip where trip.id = p_trip_id
            )),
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

commit;

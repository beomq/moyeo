begin;

-- Nobody ever called claim_push_event, so the list in the app stayed empty and
-- no phone was told anything. A notice is now written in the transaction of the
-- event itself: it cannot be lost on the way, and it also exists for what people
-- do in an app that is already installed. send-push only delivers what is here.
drop function public.claim_push_event(uuid, text, uuid, text);
drop table public.push_event_claims;

-- Rows from before count as delivered. source_id is the expense, the settlement or
-- the new member a notice is about, and it goes with the account it names.
alter table public.notifications
  add column pushed_at timestamptz default now(),
  add column source_id uuid,
  add column named_user_id uuid references public.profiles(id) on delete cascade;
alter table public.notifications alter column pushed_at drop default;
-- What a notice says is the server's. Its owner only marks it as read.
revoke update on public.notifications from public, anon, authenticated;
grant update (is_read) on public.notifications to authenticated;
create index notifications_named_user_idx on public.notifications (named_user_id)
  where named_user_id is not null;
create index notifications_trip_idx on public.notifications (trip_id, created_at);
-- One notice for one person and event depends on this index of 202606080002.
create unique index if not exists notifications_user_dedupe_idx
  on public.notifications (user_id, dedupe_key);

create table public.notification_settings (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  push_enabled boolean not null default true,
  member_join boolean not null default true,
  money_request boolean not null default true
);
alter table public.notification_settings enable row level security;
revoke all on public.notification_settings from public, anon, authenticated;
grant select, insert, update on public.notification_settings to authenticated;
grant select on public.notification_settings to service_role;
create policy notification_settings_read_own on public.notification_settings
  for select to authenticated using (user_id = (select auth.uid()));
create policy notification_settings_insert_own on public.notification_settings
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy notification_settings_update_own on public.notification_settings
  for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- What there is to tell about one event, and to whom, as things stand now. It is
-- asked twice: when the event is written down, and again when the phones are
-- told, because by then the money may be paid and the request withdrawn.
create function private.trip_notices(p_type text, p_trip_id uuid, p_source_id uuid)
returns table (user_id uuid, title text, body text, url text, named_user_id uuid)
language sql
stable
set search_path = pg_catalog
as $$
  select other.user_id, '새 멤버',
    private.short_text(coalesce(joined.name, '여행 멤버'), 40) || '님이 여행에 참여했어요.',
    '/trips/' || p_trip_id, joined.id
  from public.trip_members member
  join public.profiles joined on joined.id = member.user_id
  join public.trip_members other on other.trip_id = member.trip_id
    and other.status = 'accepted' and other.user_id <> member.user_id
  where p_type = 'member_join'
    and member.trip_id = p_trip_id and member.user_id = p_source_id and member.status = 'accepted'

  union all
  select asked.user_id, '회비 요청',
    private.short_text(coalesce(asking.name, '여행 멤버'), 40) || '님이 회비를 보내 달라고 했어요: "'
      || private.short_text(expense.title, 150) || '" · '
      || private.money_text(expense.total_amount, expense.currency),
    '/trips/' || p_trip_id || '?tab=expenses', asking.id
  from public.expenses expense
  join public.profiles asking on asking.id = expense.created_by
  join public.trip_members asked on asked.trip_id = expense.trip_id
    and asked.user_id = expense.paid_by and asked.status = 'accepted'
  cross join private.try_json_object(expense.memo) flags
  where p_type = 'deposit_request'
    and expense.trip_id = p_trip_id and expense.id = p_source_id
    and expense.paid_by <> expense.created_by
    and flags -> 'isDeposit' = 'true'::jsonb
    and flags -> 'isRequest' = 'true'::jsonb
    and coalesce(flags ->> 'requestStatus', 'pending') = 'pending'

  union all
  select owed.user_id, '정산 요청',
    case when owed.receivers = 1
      then private.short_text(coalesce(receiver.name, '여행 멤버'), 40) || '님'
      else '멤버 ' || owed.receivers || '명'
    end || '에게 보낼 돈이 있어요: '
      || private.money_text(owed.amount_minor / power(10::numeric, owed.exponent), owed.base_currency),
    '/trips/' || p_trip_id || '?tab=expenses', receiver.id
  from (
    select transfer.from_user_id as user_id, batch.base_currency, batch.exponent,
      count(*) as receivers, sum(transfer.amount_minor) as amount_minor,
      min(transfer.to_user_id::text)::uuid as receiver_id
    from private.settlement_batches batch
    join private.settlement_transfers transfer on transfer.batch_id = batch.id
      and transfer.received_at is null
    join public.trip_members sender on sender.trip_id = batch.trip_id
      and sender.user_id = transfer.from_user_id and sender.status = 'accepted'
    join public.trip_members taker on taker.trip_id = batch.trip_id
      and taker.user_id = transfer.to_user_id and taker.status = 'accepted'
    where p_type = 'settlement'
      and batch.trip_id = p_trip_id and batch.id = p_source_id
      and batch.status in ('open', 'partial')
      -- What the settlement screen asks as well: one that stands still asks nobody.
      and private.batch_issue(batch.id) is null
      and transfer.from_user_id is distinct from batch.opened_by
    group by transfer.from_user_id, batch.base_currency, batch.exponent
  ) owed
  left join public.profiles receiver on receiver.id = owed.receiver_id and owed.receivers = 1
$$;

-- A notice is an extra: when it cannot be written, the join, the request or the
-- settlement still goes through.
create function private.write_trip_notices(p_type text, p_trip_id uuid, p_source_id uuid)
returns void
language plpgsql
volatile
set search_path = pg_catalog
as $$
begin
  insert into public.notifications (
    trip_id, user_id, type, title, body, url, dedupe_key, source_id, named_user_id
  )
  select p_trip_id, notice.user_id, p_type, notice.title, notice.body, notice.url,
    p_type || ':' || p_trip_id || ':' || p_source_id, p_source_id, notice.named_user_id
  from private.trip_notices(p_type, p_trip_id, p_source_id) notice
  on conflict (user_id, dedupe_key) do nothing;
exception when others then
  raise warning '% notice failed: %', p_type, sqlstate;
end;
$$;

create function private.notify_member_join()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  perform private.write_trip_notices('member_join', new.trip_id, new.user_id);
  return null;
end;
$$;
create trigger notify_member_join
  after insert or update of status on public.trip_members
  for each row when (new.status = 'accepted'::public.member_status)
  execute function private.notify_member_join();

create function private.notify_deposit_request()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  perform private.write_trip_notices('deposit_request', new.trip_id, new.id);
  return null;
end;
$$;
create trigger notify_deposit_request
  after insert on public.expenses
  for each row when (new.memo like '%"isRequest"%')
  execute function private.notify_deposit_request();

-- The record of the command is the last thing written about a started settlement:
-- by then its expenses are bound to it and it can be read as a whole.
create function private.notify_settlement()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  perform private.write_trip_notices('settlement', batch.trip_id, batch.id)
  from private.settlement_batches batch where batch.id = new.batch_id;
  return null;
end;
$$;
create trigger notify_settlement
  after insert on private.settlement_events
  for each row when (new.operation = 'open_settlement_batch')
  execute function private.notify_settlement();

-- Who leaves keeps nothing about the trip.
create function private.forget_left_trip_notices()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  -- The whole trip is going, and its notices with it.
  if not exists (select 1 from public.trips trip where trip.id = old.trip_id) then
    return null;
  end if;
  -- Somebody coming back at this moment writes the very rows deleted here.
  perform private.lock_trip_membership(old.trip_id);
  delete from public.notifications notice
  where notice.trip_id = old.trip_id and notice.user_id = old.user_id;
  return null;
end;
$$;
create trigger forget_left_trip_notices
  after delete on public.trip_members
  for each row execute function private.forget_left_trip_notices();

revoke all on function private.trip_notices(text, uuid, uuid), private.write_trip_notices(text, uuid, uuid),
  private.notify_member_join(), private.notify_deposit_request(), private.notify_settlement(),
  private.forget_left_trip_notices()
  from public, anon, authenticated, service_role;

-- Takes what goes to the phones now, at most once, and answers with it. A notice
-- that is no longer true goes away, however old it is. One that waits (switched off, no phone, too
-- many in a minute) is not marked, and may go later within its hour.
-- The texts name sums, so they go to send-push alone and never to the caller.
create function public.claim_trip_pushes(p_actor_id uuid, p_trip_id uuid)
returns table (notification_id uuid, recipient_id uuid, title text, body text, url text)
language plpgsql
security definer
volatile
set search_path = pg_catalog
as $$
declare
  caller text := coalesce(current_setting('request.jwt.claim.sub', true), '');
begin
  if not exists (
    select 1 from public.trip_members member
    where member.trip_id = p_trip_id and member.user_id = p_actor_id and member.status = 'accepted'
  ) then
    raise exception using errcode = '42501', message = 'push_denied';
  end if;
  -- A settlement is readable to the members of its trip only, and send-push is
  -- none, so it is read as the member who calls.
  perform set_config('request.jwt.claim.sub', p_actor_id::text, true);

  -- One taker at a time, so that the count of the last minute holds, and nobody
  -- joins or leaves in between.
  perform private.lock_trip_membership(p_trip_id);

  return query
    with waiting as (
      select notice.id, notice.user_id, notice.type, notice.source_id, notice.created_at
      from public.notifications notice
      where notice.trip_id = p_trip_id
        and notice.pushed_at is null
      order by notice.id
      for update skip locked
    ), true_now as (
      select waiting.id, waiting.type, waiting.created_at, fact.*
      from waiting
      cross join lateral private.trip_notices(waiting.type, p_trip_id, waiting.source_id) fact
      where fact.user_id = waiting.user_id
    ), outdated as (
      delete from public.notifications notice
      using waiting
      where notice.id = waiting.id
        and not exists (select 1 from true_now where true_now.id = waiting.id)
    ), recent as (
      select notice.user_id, count(*) as pushed
      from public.notifications notice
      where notice.trip_id = p_trip_id and notice.pushed_at > now() - interval '1 minute'
      group by notice.user_id
    ), wanted as (
      select true_now.*,
        row_number() over (partition by true_now.user_id order by true_now.created_at desc, true_now.id)
          + coalesce(recent.pushed, 0) as nth
      from true_now
      left join recent on recent.user_id = true_now.user_id
      left join public.notification_settings settings on settings.user_id = true_now.user_id
      where true_now.created_at > now() - interval '1 hour'
        and exists (select 1 from public.push_subscriptions phone where phone.user_id = true_now.user_id)
        and (settings.user_id is null
          or settings.push_enabled and case true_now.type
            when 'member_join' then settings.member_join
            else settings.money_request
          end)
    )
    update public.notifications notice
    set pushed_at = now(), title = wanted.title, body = wanted.body, url = wanted.url,
      named_user_id = wanted.named_user_id
    from wanted
    where notice.id = wanted.id and wanted.nth <= 10
    returning notice.id, notice.user_id, notice.title, notice.body, notice.url;
  perform set_config('request.jwt.claim.sub', caller, true);
end;
$$;
revoke all on function public.claim_trip_pushes(uuid, uuid) from public, anon, authenticated;
grant execute on function public.claim_trip_pushes(uuid, uuid) to service_role;

commit;

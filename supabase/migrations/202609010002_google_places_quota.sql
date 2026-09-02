begin;

create table public.google_places_quota (
  user_id uuid not null references auth.users(id) on delete cascade,
  quota_kind text not null check (quota_kind in ('search', 'photo')),
  window_started_at timestamptz not null,
  usage_count integer not null check (usage_count > 0),
  primary key (user_id, quota_kind)
);

alter table public.google_places_quota enable row level security;
revoke all on table public.google_places_quota from public, anon, authenticated;

create function public.consume_google_places_quota(p_kind text)
returns boolean
language plpgsql
security definer
volatile
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  current_window timestamptz := date_trunc('hour', clock_timestamp());
  request_limit integer;
  consumed_count integer;
begin
  if actor_id is null then
    raise exception 'not_authenticated';
  end if;

  request_limit := case p_kind
    when 'search' then 30
    when 'photo' then 120
    else null
  end;
  if request_limit is null then
    raise exception 'quota_kind_invalid';
  end if;

  insert into public.google_places_quota (
    user_id,
    quota_kind,
    window_started_at,
    usage_count
  ) values (
    actor_id,
    p_kind,
    current_window,
    1
  )
  on conflict (user_id, quota_kind) do update
  set window_started_at = case
        when google_places_quota.window_started_at < current_window then current_window
        else google_places_quota.window_started_at
      end,
      usage_count = case
        when google_places_quota.window_started_at < current_window then 1
        else google_places_quota.usage_count + 1
      end
  where google_places_quota.window_started_at < current_window
     or google_places_quota.usage_count < request_limit
  returning usage_count into consumed_count;

  return consumed_count is not null;
end;
$$;

alter function public.consume_google_places_quota(text) owner to postgres;
revoke all on function public.consume_google_places_quota(text)
  from public, anon, service_role;
grant execute on function public.consume_google_places_quota(text)
  to authenticated;

commit;

begin;

alter table public.profiles enable row level security;
alter table public.trips enable row level security;
alter table public.trip_invites enable row level security;

-- Reconcile every read-capable policy rather than relying on historical names.
-- A future issuance/revocation RPC belongs to Task 5; clients get no direct
-- trip_invites table surface in this migration.
do $$
declare
  target_table text;
  target_policy record;
begin
  foreach target_table in array array['profiles', 'trips', 'trip_invites']
  loop
    for target_policy in
      select policyname
      from pg_catalog.pg_policies
      where schemaname = 'public'
        and tablename = target_table
        and cmd in ('SELECT', 'ALL')
    loop
      execute format(
        'drop policy if exists %I on public.%I',
        target_policy.policyname,
        target_table
      );
    end loop;
  end loop;
end;
$$;

drop function if exists public.can_read_profile(uuid);

create policy "profiles_read_self"
  on public.profiles
  for select to authenticated
  using (id = auth.uid());

create policy "trips_read_members"
  on public.trips
  for select to authenticated
  using (public.is_trip_member(id));

create or replace function public.list_trip_member_displays(p_trip_id uuid)
returns table (
  id uuid,
  name text,
  avatar_url text
)
language sql
security definer
volatile
set search_path = pg_catalog, public
as $$
  select profile.id, profile.name, profile.avatar_url
  from public.trip_members member
  join public.profiles profile on profile.id = member.user_id
  where member.trip_id = p_trip_id
    and member.status = 'accepted'
    and auth.uid() is not null
    and exists (
      select 1
      from public.trip_members viewer
      where viewer.trip_id = p_trip_id
        and viewer.user_id = auth.uid()
        and viewer.status = 'accepted'
    )
  order by profile.id;
$$;

alter function public.list_trip_member_displays(uuid) owner to postgres;
revoke all on function public.list_trip_member_displays(uuid)
  from public, anon, authenticated;
grant execute on function public.list_trip_member_displays(uuid)
  to authenticated, service_role;

revoke all on function public.accept_trip_invite(text) from public, anon;
grant execute on function public.accept_trip_invite(text)
  to authenticated, service_role;

revoke all on public.profiles from public, anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
grant all on public.profiles to service_role;

revoke all on public.trips from public, anon, authenticated;
grant select, insert, update, delete on public.trips to authenticated;
grant all on public.trips to service_role;

revoke all on public.trip_invites from public, anon, authenticated;
grant all on public.trip_invites to service_role;

commit;

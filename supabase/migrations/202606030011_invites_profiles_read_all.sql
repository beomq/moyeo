-- profiles select RLS 정책을 완화하여 누구나 프로필(이름, 아바타)을 조회할 수 있도록 허용
drop policy if exists "profiles_read_self" on public.profiles;

create policy "profiles_read_all"
  on public.profiles
  for select
  using (true);

-- trip_invites select RLS 정책을 완화하여 누구나 초대장 정보를 읽을 수 있도록 허용
drop policy if exists "invites_read_all" on public.trip_invites;

create policy "invites_read_all"
  on public.trip_invites
  for select
  using (true);

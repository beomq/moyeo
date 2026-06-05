-- 1. accept_trip_invite 함수 수정: 'viewer' 대신 invite_row.role 사용하도록 변경
create or replace function public.accept_trip_invite(p_token text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  invite_row public.trip_invites%rowtype;
  current_email text;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;

  select * into invite_row from public.trip_invites
  where token = p_token and is_active and expires_at > now() and used_count < max_uses
  for update;

  if invite_row.id is null then
    raise exception 'invite_unavailable';
  end if;

  if invite_row.email is not null then
    select email into current_email from auth.users where id = auth.uid();
    if current_email is null or lower(current_email) <> lower(invite_row.email) then
      raise exception 'invite_email_mismatch';
    end if;
  end if;

  insert into public.trip_members (trip_id, user_id, role, status, joined_at)
  values (invite_row.trip_id, auth.uid(), invite_row.role, 'accepted', now())
  on conflict (trip_id, user_id) do update set status = 'accepted', joined_at = now();
  update public.trip_invites set used_count = used_count + 1 where id = invite_row.id;
  return invite_row.trip_id;
end;
$$;

-- 2. trip_members 및 trip_invites 테이블의 기본 role 값을 'editor'로 변경
alter table public.trip_members alter column role set default 'editor'::public.trip_role;
alter table public.trip_invites alter column role set default 'editor'::public.trip_role;

-- 3. 기존에 'viewer' 역할로 잘못 들어간 멤버들의 역할을 'editor'로 일괄 수정
update public.trip_members
set role = 'editor'::public.trip_role
where role = 'viewer'::public.trip_role;

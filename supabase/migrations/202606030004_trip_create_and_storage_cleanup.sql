create or replace function public.create_trip_with_owner(
  p_title text,
  p_start_date date,
  p_end_date date,
  p_description text,
  p_base_currency text,
  p_gphotos_album_url text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  new_trip_id uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;

  insert into public.trips (
    title,
    start_date,
    end_date,
    description,
    base_currency,
    gphotos_album_url,
    created_by
  ) values (
    p_title,
    p_start_date,
    p_end_date,
    nullif(p_description, ''),
    upper(p_base_currency),
    nullif(p_gphotos_album_url, ''),
    auth.uid()
  ) returning id into new_trip_id;

  insert into public.trip_members (trip_id, user_id, role, status, joined_at)
  values (new_trip_id, auth.uid(), 'owner', 'accepted', now());

  return new_trip_id;
end;
$$;

revoke execute on function public.create_trip_with_owner(text, date, date, text, text, text) from public, anon;
grant execute on function public.create_trip_with_owner(text, date, date, text, text, text) to authenticated;

create or replace function public.accept_trip_invite(p_token text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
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
  values (invite_row.trip_id, auth.uid(), 'viewer', 'accepted', now())
  on conflict (trip_id, user_id) do update set status = 'accepted', joined_at = now();

  update public.trip_invites set used_count = used_count + 1 where id = invite_row.id;
  return invite_row.trip_id;
end;
$$;

revoke execute on function public.accept_trip_invite(text) from public, anon;
grant execute on function public.accept_trip_invite(text) to authenticated;

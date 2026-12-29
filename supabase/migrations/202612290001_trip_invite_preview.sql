begin;

-- Lets a signed-in invitee see what accept_trip_invite would join, without
-- joining. Checks and refusals follow accept_trip_invite in the same order,
-- except that an accepted member is recognized on an ended or used up invite.
create or replace function public.preview_trip_invite(p_token text)
returns jsonb
language plpgsql
security definer
stable
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  invite_row public.trip_invites%rowtype;
  current_email text;
  is_member boolean;
  preview jsonb;
begin
  if actor_id is null then
    raise exception 'not_authenticated';
  end if;

  if p_token is null
    or char_length(p_token) > 128
    or p_token !~ '^[A-Za-z0-9_-]+$' then
    raise exception 'invite_unavailable';
  end if;

  select *
  into invite_row
  from public.trip_invites
  where token = p_token;

  if not found
    or not invite_row.is_active
    or invite_row.role not in ('editor'::public.trip_role, 'viewer'::public.trip_role) then
    raise exception 'invite_unavailable';
  end if;

  is_member := exists (
    select 1
    from public.trip_members member
    where member.trip_id = invite_row.trip_id
      and member.user_id = actor_id
      and member.status = 'accepted'::public.member_status
  );

  if not is_member and invite_row.expires_at <= now() then
    raise exception 'invite_unavailable';
  end if;

  if invite_row.email is not null then
    select lower(btrim(email))
    into current_email
    from auth.users
    where id = actor_id;

    if current_email is distinct from lower(btrim(invite_row.email)) then
      raise exception 'invite_email_mismatch';
    end if;
  end if;

  if not is_member and invite_row.used_count >= invite_row.max_uses then
    raise exception 'invite_unavailable';
  end if;

  select jsonb_build_object(
    'title', trip.title,
    'start_date', trip.start_date,
    'end_date', trip.end_date,
    'is_member', is_member
  )
  into strict preview
  from public.trips trip
  where trip.id = invite_row.trip_id;

  if is_member then
    preview := preview || jsonb_build_object('trip_id', invite_row.trip_id);
  end if;

  return preview;
end;
$$;

alter function public.preview_trip_invite(text) owner to postgres;
revoke all on function public.preview_trip_invite(text)
  from public, anon, service_role;
grant execute on function public.preview_trip_invite(text)
  to authenticated;

commit;

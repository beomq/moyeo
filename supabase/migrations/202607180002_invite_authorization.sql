begin;

create or replace function public.create_trip_invite(
  p_trip_id uuid,
  p_role public.trip_role,
  p_email text default null,
  p_expires_at timestamptz default null,
  p_max_uses integer default null
)
returns text
language plpgsql
security definer
volatile
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  issuer_role public.trip_role;
  normalized_email text;
  bounded_expiry timestamptz;
  bounded_max_uses integer;
  issued_token text;
begin
  if actor_id is null then
    raise exception 'not_authenticated';
  end if;

  if p_role not in ('editor'::public.trip_role, 'viewer'::public.trip_role) then
    raise exception 'invite_role_forbidden';
  end if;

  select member.role
  into issuer_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor_id
    and member.status = 'accepted'::public.member_status
  for update;

  if issuer_role is null
    or issuer_role not in ('owner'::public.trip_role, 'editor'::public.trip_role) then
    raise exception 'invite_issuer_forbidden';
  end if;

  normalized_email := nullif(lower(btrim(p_email)), '');
  if normalized_email is not null
    and (
      char_length(normalized_email) > 320
      or normalized_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    ) then
    raise exception 'invite_email_invalid';
  end if;

  bounded_expiry := coalesce(
    date_trunc('second', p_expires_at),
    date_trunc('second', now() + interval '7 days')
  );
  if bounded_expiry <= now()
    or bounded_expiry > now() + interval '30 days' then
    raise exception 'invite_expiry_invalid';
  end if;

  bounded_max_uses := coalesce(p_max_uses, 10);
  if bounded_max_uses not between 1 and 10 then
    raise exception 'invite_use_limit_invalid';
  end if;

  insert into public.trip_invites (
    trip_id,
    email,
    role,
    expires_at,
    max_uses,
    created_by
  ) values (
    p_trip_id,
    normalized_email,
    p_role,
    bounded_expiry,
    bounded_max_uses,
    actor_id
  )
  returning token into issued_token;

  return issued_token;
end;
$$;

alter function public.create_trip_invite(
  uuid,
  public.trip_role,
  text,
  timestamptz,
  integer
) owner to postgres;
revoke all on function public.create_trip_invite(uuid, public.trip_role, text, timestamptz, integer)
  from public, anon, service_role;
grant execute on function public.create_trip_invite(uuid, public.trip_role, text, timestamptz, integer)
  to authenticated;

create or replace function public.revoke_trip_invite(
  p_trip_id uuid,
  p_token text
)
returns void
language plpgsql
security definer
volatile
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  issuer_role public.trip_role;
begin
  if actor_id is null then
    raise exception 'not_authenticated';
  end if;

  select member.role
  into issuer_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor_id
    and member.status = 'accepted'::public.member_status
  for update;

  if issuer_role is distinct from 'owner'::public.trip_role then
    raise exception 'invite_revocation_forbidden';
  end if;

  if p_token is null
    or char_length(p_token) > 128
    or p_token !~ '^[A-Za-z0-9_-]+$' then
    raise exception 'invite_unavailable';
  end if;

  update public.trip_invites
  set is_active = false
  where trip_id = p_trip_id
    and token = p_token
    and is_active;

  if not found then
    raise exception 'invite_unavailable';
  end if;
end;
$$;

alter function public.revoke_trip_invite(uuid, text) owner to postgres;
revoke all on function public.revoke_trip_invite(uuid, text)
  from public, anon, service_role;
grant execute on function public.revoke_trip_invite(uuid, text)
  to authenticated;

create or replace function public.accept_trip_invite(p_token text)
returns uuid
language plpgsql
security definer
volatile
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  invite_row public.trip_invites%rowtype;
  current_email text;
  existing_status public.member_status;
  membership_changed boolean;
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
  where token = p_token
  for update;

  if not found
    or not invite_row.is_active
    or invite_row.expires_at <= now()
    or invite_row.role not in ('editor'::public.trip_role, 'viewer'::public.trip_role) then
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

  select member.status
  into existing_status
  from public.trip_members member
  where member.trip_id = invite_row.trip_id
    and member.user_id = actor_id
  for update;

  if existing_status = 'accepted'::public.member_status then
    return invite_row.trip_id;
  end if;

  if invite_row.used_count >= invite_row.max_uses then
    raise exception 'invite_unavailable';
  end if;

  insert into public.trip_members (trip_id, user_id, role, status, joined_at)
  values (
    invite_row.trip_id,
    actor_id,
    invite_row.role,
    'accepted'::public.member_status,
    now()
  )
  on conflict (trip_id, user_id) do update
  set role = excluded.role,
      status = excluded.status,
      joined_at = excluded.joined_at
  where public.trip_members.status = 'pending'::public.member_status
  returning true into membership_changed;

  if membership_changed is null then
    return invite_row.trip_id;
  end if;

  update public.trip_invites
  set used_count = used_count + 1
  where id = invite_row.id
    and used_count < max_uses;

  if not found then
    raise exception 'invite_unavailable';
  end if;

  return invite_row.trip_id;
end;
$$;

alter function public.accept_trip_invite(text) owner to postgres;
revoke all on function public.accept_trip_invite(text) from public, anon;
grant execute on function public.accept_trip_invite(text) to authenticated, service_role;

commit;

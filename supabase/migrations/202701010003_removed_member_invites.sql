begin;

-- An invite link lives up to 30 days and ten uses, so somebody an owner had
-- removed could walk back in with the link they first came by. Remember the
-- removal and refuse that person every invite older than it. A newer invite,
-- and everybody else's use of the old one, stay as they are.
create table private.trip_member_removals (
  trip_id uuid not null references public.trips(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  removed_at timestamptz not null,
  primary key (trip_id, user_id)
);
revoke all on private.trip_member_removals from public, anon, authenticated, service_role;

-- The time of a removal is the clock's, so that of an invite must be too: with
-- now(), a link made after the removal in the same transaction looked older.
alter table public.trip_invites alter column created_at set default clock_timestamp();

-- One lock for the memberships of a trip, held to the end of the transaction.
-- Taken after the row of the member and before anything of the settlement, by
-- a removal and by an acceptance alike.
create function private.lock_trip_membership(p_trip_id uuid)
returns void
language sql
volatile
set search_path = pg_catalog
as $$
  select pg_advisory_xact_lock(hashtextextended('trip-membership:' || p_trip_id::text, 0));
$$;

create function private.remember_member_removal()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  -- Leaving on one's own, account erasure and trip deletion are not removals.
  if auth.uid() is null or auth.uid() = old.user_id
    or not exists (select 1 from public.trips trip where trip.id = old.trip_id) then
    return null;
  end if;
  perform private.lock_trip_membership(old.trip_id);
  insert into private.trip_member_removals (trip_id, user_id, removed_at)
  values (old.trip_id, old.user_id, clock_timestamp())
  on conflict (trip_id, user_id) do update set removed_at = excluded.removed_at;
  return null;
end;
$$;

create function private.removed_since_invite(p_trip_id uuid, p_user_id uuid, p_invited_at timestamptz)
returns boolean
language sql
stable
set search_path = pg_catalog
as $$
  select exists (
    select 1
    from private.trip_member_removals removal
    where removal.trip_id = p_trip_id
      and removal.user_id = p_user_id
      and removal.removed_at >= p_invited_at
  );
$$;

revoke all on function private.lock_trip_membership(uuid) from public, anon, authenticated, service_role;
revoke all on function private.remember_member_removal() from public, anon, authenticated, service_role;
revoke all on function private.removed_since_invite(uuid, uuid, timestamptz)
  from public, anon, authenticated, service_role;

create trigger remember_member_removal
  after delete on public.trip_members
  for each row when (old.status = 'accepted'::public.member_status)
  execute function private.remember_member_removal();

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

  -- While this waited, another acceptance and a removal may have come and gone.
  -- Read again under the lock, without locking the row: a removal under way
  -- already has that row and waits for this lock.
  perform private.lock_trip_membership(invite_row.trip_id);
  if exists (
    select 1
    from public.trip_members member
    where member.trip_id = invite_row.trip_id
      and member.user_id = actor_id
      and member.status = 'accepted'::public.member_status
  ) then
    return invite_row.trip_id;
  end if;

  if private.removed_since_invite(invite_row.trip_id, actor_id, invite_row.created_at) then
    raise exception 'invite_unavailable';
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

  if not is_member
    and private.removed_since_invite(invite_row.trip_id, actor_id, invite_row.created_at) then
    raise exception 'invite_unavailable';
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

commit;

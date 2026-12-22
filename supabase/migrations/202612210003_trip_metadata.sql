begin;

create role trip_metadata_writer_20261221 nologin noinherit nobypassrls;
grant trip_metadata_writer_20261221 to postgres;
grant usage on schema public, private to trip_metadata_writer_20261221;
-- M/01 exposes only auth.uid() through this private accessor.
grant execute on function private.settlement_actor(), public.trip_role(uuid),
  public.is_trip_member(uuid) to trip_metadata_writer_20261221;
grant select (id,title,start_date,end_date,description,base_currency,updated_at),
  update (title,start_date,end_date,description,updated_at) on public.trips
  to trip_metadata_writer_20261221;
create policy metadata_owner_read on public.trips for select to trip_metadata_writer_20261221
  using (public.trip_role(id) = 'owner');

-- FOR SHARE requires an UPDATE column and a visible UPDATE row, including
-- the owner row excluded by members_update_by_owner. Never permit a write.
grant select (trip_id,user_id,status,role), update (id) on public.trip_members
  to trip_metadata_writer_20261221;
create policy metadata_member_read on public.trip_members as restrictive
  for select to trip_metadata_writer_20261221
  using (public.trip_role(trip_id) = 'owner' and status = 'accepted');
create policy metadata_member_lock on public.trip_members
  for update to trip_metadata_writer_20261221
  using (public.trip_role(trip_id) = 'owner' and status = 'accepted')
  with check (false);

-- Shared trip metadata is merged server-side under the trip row lock, so a
-- treasurer assignment and a concurrent title/date/cover edit both survive.
-- Only the allowed keys are touched; unknown description keys are preserved and
-- country/city are never synthesized. The treasurer is a display label only and
-- grants no capability. Every edit keeps the existing owner-only trips UPDATE
-- policy ("trips_update_owner").
create or replace function public.patch_trip_metadata(
  p_trip_id uuid,
  p_patch jsonb
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog
as $$
declare
  actor_id uuid := private.settlement_actor();
  trip_row record;
  membership record;
  is_owner boolean := false;
  accepted_target boolean := false;
  affected_rows integer;
  next_title text;
  next_start date;
  next_end date;
  description_object jsonb;
  cover_path text;
  treasurer_id uuid;
begin
  if actor_id is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_trip_id is null or p_patch is null or jsonb_typeof(p_patch) <> 'object'
    or p_patch = '{}'::jsonb then
    raise exception 'trip_metadata_invalid' using errcode = '22023';
  end if;
  if exists (
    select 1
    from jsonb_object_keys(p_patch) as patch_key
    where patch_key not in (
      'title', 'start_date', 'end_date', 'cover_image_path', 'treasurer_id'
    )
  ) then
    raise exception 'trip_metadata_unknown_key' using errcode = '22023';
  end if;

  if p_patch ? 'title' then
    next_title := regexp_replace(p_patch ->> 'title', '^[[:space:]]+|[[:space:]]+$', '', 'g');
    if jsonb_typeof(p_patch -> 'title') <> 'string' or next_title = '' then
      raise exception 'trip_metadata_invalid' using errcode = '22023';
    end if;
  end if;
  if (p_patch ? 'start_date') <> (p_patch ? 'end_date') then
    raise exception 'trip_metadata_invalid' using errcode = '22023';
  end if;
  if p_patch ? 'start_date' then
    if jsonb_typeof(p_patch -> 'start_date') <> 'string'
      or jsonb_typeof(p_patch -> 'end_date') <> 'string'
      or (p_patch ->> 'start_date') !~ '^\d{4}-\d{2}-\d{2}$'
      or (p_patch ->> 'end_date') !~ '^\d{4}-\d{2}-\d{2}$' then
      raise exception 'trip_metadata_invalid' using errcode = '22023';
    end if;
    begin
      next_start := (p_patch ->> 'start_date')::date;
      next_end := (p_patch ->> 'end_date')::date;
    exception when invalid_datetime_format or datetime_field_overflow then
      raise exception 'trip_metadata_invalid' using errcode = '22023';
    end;
    if next_end < next_start then
      raise exception 'trip_metadata_invalid_range' using errcode = '22023';
    end if;
  end if;
  if p_patch ? 'cover_image_path' then
    if jsonb_typeof(p_patch -> 'cover_image_path') = 'string' then
      cover_path := p_patch ->> 'cover_image_path';
      -- Only objects inside this trip's own storage folder may become its cover.
      if cover_path !~ ('^trips/' || p_trip_id::text || '/cover_[0-9]+[.]jpg$') then
        raise exception 'trip_metadata_invalid_cover' using errcode = '22023';
      end if;
    elsif jsonb_typeof(p_patch -> 'cover_image_path') <> 'null' then
      raise exception 'trip_metadata_invalid_cover' using errcode = '22023';
    end if;
  end if;
  if p_patch ? 'treasurer_id' then
    if jsonb_typeof(p_patch -> 'treasurer_id') <> 'string'
      or (p_patch ->> 'treasurer_id') !~*
        '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'trip_metadata_invalid' using errcode = '22023';
    end if;
    treasurer_id := (p_patch ->> 'treasurer_id')::uuid;
  end if;

  -- Lock order: trip row, then the involved memberships by user id.
  select trip.description into trip_row
  from public.trips trip
  where trip.id = p_trip_id
  for update;
  if not found then
    raise exception 'trip_metadata_forbidden' using errcode = '42501';
  end if;

  -- Authorize only rows actually locked, never a later unlocked rejoin.
  for membership in
    select member.user_id, member.role
    from public.trip_members member
    where member.trip_id = p_trip_id
      and member.user_id in (actor_id, treasurer_id)
      and member.status = 'accepted'::public.member_status
    order by member.user_id
    for share
  loop
    if membership.user_id = actor_id and membership.role = 'owner'::public.trip_role then
      is_owner := true;
    end if;
    if membership.user_id = treasurer_id then
      accepted_target := true;
    end if;
  end loop;
  if not is_owner then
    raise exception 'trip_metadata_forbidden' using errcode = '42501';
  end if;

  if treasurer_id is not null and not accepted_target then
    raise exception 'trip_treasurer_not_accepted' using errcode = '22023';
  end if;

  if p_patch ?| array['cover_image_path', 'treasurer_id'] then
    if trip_row.description is null or pg_catalog.btrim(trip_row.description) = '' then
      description_object := '{}'::jsonb;
    else
      begin
        description_object := trip_row.description::jsonb;
      exception when invalid_text_representation then
        -- Free text is preserved verbatim rather than rewritten into JSON.
        raise exception 'trip_description_not_mergeable' using errcode = '22023';
      end;
      if jsonb_typeof(description_object) <> 'object' then
        raise exception 'trip_description_not_mergeable' using errcode = '22023';
      end if;
    end if;
    if p_patch ? 'cover_image_path' then
      description_object := description_object
        || jsonb_build_object('coverImageUrl', to_jsonb(cover_path));
    end if;
    if treasurer_id is not null then
      description_object := description_object
        || jsonb_build_object('treasurerId', treasurer_id::text);
    end if;
  end if;

  update public.trips trip
  set title = coalesce(next_title, trip.title),
      start_date = coalesce(next_start, trip.start_date),
      end_date = coalesce(next_end, trip.end_date),
      description = coalesce(description_object::text, trip.description),
      updated_at = now()
  where trip.id = p_trip_id
  returning trip.id, trip.title, trip.start_date, trip.end_date, trip.description,
    trip.base_currency, trip.updated_at into trip_row;
  get diagnostics affected_rows = row_count;
  if affected_rows <> 1 then
    raise exception 'trip_metadata_forbidden' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'affected_rows', affected_rows,
    'id', trip_row.id,
    'title', trip_row.title,
    'start_date', trip_row.start_date,
    'end_date', trip_row.end_date,
    'description', trip_row.description,
    'base_currency', trip_row.base_currency,
    'updated_at', trip_row.updated_at
  );
end;
$$;

grant create on schema public to trip_metadata_writer_20261221;
alter function public.patch_trip_metadata(uuid, jsonb) owner to trip_metadata_writer_20261221;
revoke create on schema public from trip_metadata_writer_20261221;
revoke all on function public.patch_trip_metadata(uuid, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.patch_trip_metadata(uuid, jsonb)
  to authenticated;

commit;

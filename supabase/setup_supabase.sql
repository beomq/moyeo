do $bootstrap_guard$
begin
  raise exception 'setup_supabase.sql is deprecated; apply supabase/migrations instead';
end
$bootstrap_guard$;

-- 1. EXTENSIONS & PROFILE TABLE
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  name text,
  avatar_url text,
  base_currency text not null default 'KRW',
  created_at timestamptz not null default now()
);

-- 2. ENUM TYPES
create type public.trip_role as enum ('owner', 'editor', 'viewer');
create type public.member_status as enum ('pending', 'accepted');
create type public.place_category as enum ('airport', 'accommodation', 'restaurant', 'cafe', 'landmark', 'shopping', 'transport', 'etc');
create type public.split_type as enum ('equal', 'item');

-- 3. CORE TABLES
create table if not exists public.trips (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  start_date date not null,
  end_date date not null,
  description text,
  cover_image_url text,
  base_currency text not null default 'KRW',
  gphotos_album_url text,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.trip_members (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role public.trip_role not null default 'viewer',
  status public.member_status not null default 'pending',
  joined_at timestamptz,
  created_at timestamptz not null default now(),
  unique(trip_id, user_id)
);

create table if not exists public.trip_invites (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  token text not null unique default replace(translate(encode(gen_random_bytes(16), 'base64'), '+/', '-_'), '=', ''),
  email text,
  role public.trip_role not null default 'viewer',
  expires_at timestamptz not null default now() + interval '7 days',
  max_uses integer not null default 10 check (max_uses > 0),
  used_count integer not null default 0 check (used_count >= 0),
  is_active boolean not null default true,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.places (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  name text not null,
  address text,
  lat numeric(10, 7) not null,
  lng numeric(10, 7) not null,
  category public.place_category not null default 'etc',
  memo text,
  review text,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.schedules (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  place_id uuid references public.places(id) on delete set null,
  title text not null,
  description text,
  start_at timestamptz not null,
  end_at timestamptz,
  sort_order numeric not null default 0,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.place_links (
  id uuid primary key default gen_random_uuid(),
  place_id uuid not null references public.places(id) on delete cascade,
  title text not null,
  url text not null,
  link_type text not null default 'etc',
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.receipts (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  expense_id uuid,
  image_url text not null,
  ocr_text text,
  parsed_store_name text,
  parsed_date date,
  parsed_total_amount numeric(12, 2),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  place_id uuid references public.places(id) on delete set null,
  schedule_id uuid references public.schedules(id) on delete set null,
  title text not null,
  total_amount numeric(12, 2) not null check (total_amount >= 0),
  currency text not null,
  fx_rate numeric(14, 6) not null check (fx_rate > 0),
  amount_base numeric(12, 2) generated always as (round(total_amount * fx_rate, 2)) stored,
  paid_by uuid not null references public.profiles(id),
  split_type public.split_type not null default 'equal',
  expense_date date not null,
  memo text,
  settlement_status text not null default 'unsplit',
  usage_type text not null default 'shared',
  receipt_id uuid references public.receipts(id) on delete set null,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.receipts add constraint receipts_expense_fk foreign key (expense_id) references public.expenses(id) on delete set null;

create table if not exists public.expense_participants (
  id uuid primary key default gen_random_uuid(),
  expense_id uuid not null references public.expenses(id) on delete cascade,
  user_id uuid not null references public.profiles(id),
  amount numeric(12, 2) not null check (amount >= 0),
  is_settled boolean not null default false,
  settled_at timestamptz,
  unique(expense_id, user_id)
);

create table if not exists public.expense_items (
  id uuid primary key default gen_random_uuid(),
  expense_id uuid not null references public.expenses(id) on delete cascade,
  name text not null,
  amount numeric(12, 2) not null check (amount >= 0),
  quantity integer not null default 1 check (quantity > 0)
);

create table if not exists public.expense_item_members (
  id uuid primary key default gen_random_uuid(),
  expense_item_id uuid not null references public.expense_items(id) on delete cascade,
  user_id uuid not null references public.profiles(id),
  unique(expense_item_id, user_id)
);

create table if not exists public.photos (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  place_id uuid references public.places(id) on delete set null,
  schedule_id uuid references public.schedules(id) on delete set null,
  uploaded_by uuid not null references public.profiles(id),
  thumbnail_url text not null,
  compressed_url text not null,
  original_url text,
  original_expires_at timestamptz,
  taken_at timestamptz not null,
  file_size bigint not null default 0,
  width integer,
  height integer,
  created_at timestamptz not null default now()
);

-- 4. DB TRIGGERS & FUNCTIONS
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, name, avatar_url)
  values (new.id, new.email, new.raw_user_meta_data->>'name', new.raw_user_meta_data->>'avatar_url')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

create or replace function public.is_trip_member(p_trip_id uuid)
returns boolean language sql security definer set search_path = public stable as $$
  select exists (
    select 1 from public.trip_members
    where trip_id = p_trip_id and user_id = auth.uid() and status = 'accepted'
  );
$$;

create or replace function public.trip_role(p_trip_id uuid)
returns text language sql security definer set search_path = public stable as $$
  select role::text from public.trip_members
  where trip_id = p_trip_id and user_id = auth.uid() and status = 'accepted'
  limit 1;
$$;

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

-- 5. ROW LEVEL SECURITY (RLS) POLICIES
alter table public.profiles enable row level security;
alter table public.trips enable row level security;
alter table public.trip_members enable row level security;
alter table public.trip_invites enable row level security;
alter table public.places enable row level security;
alter table public.schedules enable row level security;
alter table public.place_links enable row level security;
alter table public.expenses enable row level security;
alter table public.expense_participants enable row level security;
alter table public.expense_items enable row level security;
alter table public.expense_item_members enable row level security;
alter table public.receipts enable row level security;
alter table public.photos enable row level security;

create policy "profiles_read_self" on public.profiles for select using (id = auth.uid());
create policy "trips_read_members" on public.trips for select using (public.is_trip_member(id));
create policy "trips_insert_owner" on public.trips for insert with check (created_by = auth.uid());
create policy "trips_update_owner" on public.trips for update using (public.trip_role(id) = 'owner');
create policy "trips_delete_owner" on public.trips for delete using (public.trip_role(id) = 'owner');

create policy "members_read_trip" on public.trip_members for select using (public.is_trip_member(trip_id));
create policy "members_manage_owner" on public.trip_members for all using (public.trip_role(trip_id) = 'owner') with check (public.trip_role(trip_id) = 'owner');
create policy "invites_manage_owner" on public.trip_invites for all using (public.trip_role(trip_id) = 'owner') with check (public.trip_role(trip_id) = 'owner');

create policy "places_read" on public.places for select using (public.is_trip_member(trip_id));
create policy "places_insert_editor" on public.places for insert with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy "places_update_editor_owner" on public.places for update using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));
create policy "places_delete_editor_owner" on public.places for delete using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));

create policy "schedules_read" on public.schedules for select using (public.is_trip_member(trip_id));
create policy "schedules_insert_editor" on public.schedules for insert with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy "schedules_update_editor_owner" on public.schedules for update using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));
create policy "schedules_delete_editor_owner" on public.schedules for delete using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));

create policy "place_links_read" on public.place_links for select using (
  exists (select 1 from public.places where places.id = place_links.place_id and public.is_trip_member(places.trip_id))
);
create policy "place_links_insert_editor" on public.place_links for insert with check (
  exists (select 1 from public.places where places.id = place_links.place_id and public.trip_role(places.trip_id) in ('owner', 'editor'))
);
create policy "place_links_change_editor_owner" on public.place_links for update using (
  exists (select 1 from public.places where places.id = place_links.place_id and (public.trip_role(places.trip_id) = 'owner' or (public.trip_role(places.trip_id) = 'editor' and place_links.created_by = auth.uid())))
);
create policy "place_links_delete_editor_owner" on public.place_links for delete using (
  exists (select 1 from public.places where places.id = place_links.place_id and (public.trip_role(places.trip_id) = 'owner' or (public.trip_role(places.trip_id) = 'editor' and place_links.created_by = auth.uid())))
);

create policy "expenses_read" on public.expenses for select using (public.is_trip_member(trip_id));
create policy "expenses_insert_editor" on public.expenses for insert with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy "expenses_update_editor_owner" on public.expenses for update using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));
create policy "expenses_delete_editor_owner" on public.expenses for delete using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));

create policy "expense_participants_read" on public.expense_participants for select using (
  exists (select 1 from public.expenses where expenses.id = expense_participants.expense_id and public.is_trip_member(expenses.trip_id))
);
create policy "expense_participants_write_editor" on public.expense_participants for all using (
  exists (select 1 from public.expenses where expenses.id = expense_participants.expense_id and public.trip_role(expenses.trip_id) in ('owner', 'editor'))
) with check (
  exists (select 1 from public.expenses where expenses.id = expense_participants.expense_id and public.trip_role(expenses.trip_id) in ('owner', 'editor'))
);

create policy "expense_items_read" on public.expense_items for select using (
  exists (select 1 from public.expenses where expenses.id = expense_items.expense_id and public.is_trip_member(expenses.trip_id))
);
create policy "expense_items_write_editor" on public.expense_items for all using (
  exists (select 1 from public.expenses where expenses.id = expense_items.expense_id and public.trip_role(expenses.trip_id) in ('owner', 'editor'))
) with check (
  exists (select 1 from public.expenses where expenses.id = expense_items.expense_id and public.trip_role(expenses.trip_id) in ('owner', 'editor'))
);

create policy "expense_item_members_read" on public.expense_item_members for select using (
  exists (
    select 1 from public.expense_items
    join public.expenses on expenses.id = expense_items.expense_id
    where expense_items.id = expense_item_members.expense_item_id and public.is_trip_member(expenses.trip_id)
  )
);
create policy "expense_item_members_write_editor" on public.expense_item_members for all using (
  exists (
    select 1 from public.expense_items
    join public.expenses on expenses.id = expense_items.expense_id
    where expense_items.id = expense_item_members.expense_item_id and public.trip_role(expenses.trip_id) in ('owner', 'editor')
  )
) with check (
  exists (
    select 1 from public.expense_items
    join public.expenses on expenses.id = expense_items.expense_id
    where expense_items.id = expense_item_members.expense_item_id and public.trip_role(expenses.trip_id) in ('owner', 'editor')
  )
);

create policy "receipts_read" on public.receipts for select using (public.is_trip_member(trip_id));
create policy "receipts_insert_editor" on public.receipts for insert with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy "receipts_update_editor_owner" on public.receipts for update using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));
create policy "receipts_delete_editor_owner" on public.receipts for delete using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));

create policy "photos_read" on public.photos for select using (public.is_trip_member(trip_id));
create policy "photos_insert_editor" on public.photos for insert with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy "photos_update_editor_owner" on public.photos for update using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and uploaded_by = auth.uid()));
create policy "photos_delete_editor_owner" on public.photos for delete using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and uploaded_by = auth.uid()));

-- 6. STORAGE BUCKETS & POLICIES
insert into storage.buckets (id, name, public) values ('trip-assets', 'trip-assets', false)
on conflict (id) do nothing;

create policy "trip_storage_member_read" on storage.objects for select using (
  bucket_id = 'trip-assets'
  and public.is_trip_member((storage.foldername(name))[2]::uuid)
);

create policy "trip_storage_editor_write" on storage.objects for insert with check (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'trips'
  and public.trip_role((storage.foldername(name))[2]::uuid) in ('owner', 'editor')
);

create or replace function public.mark_expired_originals_deleted()
returns setof public.photos language sql security definer set search_path = public as $$
  update public.photos
  set original_url = null
  where original_url is not null and original_expires_at < now()
  returning *;
$$;

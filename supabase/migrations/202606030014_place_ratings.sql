-- Create place ratings table
create table if not exists public.place_ratings (
  id uuid primary key default gen_random_uuid(),
  place_id uuid not null references public.places(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  rating integer not null check (rating >= 1 and rating <= 5),
  created_at timestamptz not null default now(),
  unique(place_id, user_id)
);

-- Enable RLS
alter table public.place_ratings enable row level security;

-- Create policies for place_ratings
create policy "ratings_read_members" on public.place_ratings for select
  using (
    exists (
      select 1 from public.places p
      where p.id = place_id and public.is_trip_member(p.trip_id)
    )
  );

create policy "ratings_insert_self" on public.place_ratings for insert
  with check (
    auth.uid() = user_id and
    exists (
      select 1 from public.places p
      where p.id = place_id and public.is_trip_member(p.trip_id)
    )
  );

create policy "ratings_update_self" on public.place_ratings for update
  using (auth.uid() = user_id);

create policy "ratings_delete_self" on public.place_ratings for delete
  using (auth.uid() = user_id);

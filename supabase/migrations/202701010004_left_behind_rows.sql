begin;

-- What somebody left in a trip belongs to the trip once they are gone. These
-- policies asked only whose row it is. Clients were still stopped by the read
-- policy, but a statement that names no column never consults that one: the
-- person could change or move an old rating, even into a trip they never
-- joined, and delete items from a shopping list they no longer see.
drop policy if exists "ratings_update_self" on public.place_ratings;
create policy "ratings_update_self" on public.place_ratings for update
  using (
    auth.uid() = user_id and
    exists (
      select 1 from public.places p
      where p.id = place_id and public.is_trip_member(p.trip_id)
    )
  )
  with check (
    auth.uid() = user_id and
    exists (
      select 1 from public.places p
      where p.id = place_id and public.is_trip_member(p.trip_id)
    )
  );

alter policy "ratings_delete_self" on public.place_ratings
  using (
    auth.uid() = user_id and
    exists (
      select 1 from public.places p
      where p.id = place_id and public.is_trip_member(p.trip_id)
    )
  );

alter policy "shopping_items_delete_owner_or_creator" on public.shopping_items
  using (
    (created_by = auth.uid() and public.is_trip_member(trip_id))
    or public.trip_role(trip_id) = 'owner'
  );

commit;

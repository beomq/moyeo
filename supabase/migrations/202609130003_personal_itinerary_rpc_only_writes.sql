begin;

-- Personal itinerary bounds are trip-relative and therefore cannot be enforced
-- by the row-only CHECK constraint. Keep reads self-scoped, but force every
-- mutation through the RPCs that lock the trip and validate accepted membership
-- plus current trip bounds.
drop policy if exists personal_itinerary_preferences_insert_self
  on public.personal_itinerary_preferences;
drop policy if exists personal_itinerary_preferences_update_self
  on public.personal_itinerary_preferences;

revoke insert, update, delete on public.personal_itinerary_preferences
  from authenticated;
grant select on public.personal_itinerary_preferences to authenticated;

commit;

begin;

-- Lists the app opens, in the order it asks for them. Without these every
-- open read the rows of all trips.
create index trip_members_user_trip_idx on public.trip_members (user_id, trip_id);
create index schedules_trip_order_idx on public.schedules (trip_id, sort_order, id);
create index places_trip_created_idx on public.places (trip_id, created_at, id);
create index photos_trip_taken_idx on public.photos (trip_id, taken_at, id);

-- Deleting a schedule, place, receipt or whole trip looks for the rows that
-- point at it, once for each deleted row.
create index expenses_schedule_idx on public.expenses (schedule_id) where schedule_id is not null;
create index expenses_place_idx on public.expenses (place_id) where place_id is not null;
create index expenses_receipt_idx on public.expenses (receipt_id) where receipt_id is not null;
create index schedules_place_idx on public.schedules (place_id) where place_id is not null;
create index photos_schedule_idx on public.photos (schedule_id) where schedule_id is not null;
create index photos_place_idx on public.photos (place_id) where place_id is not null;

-- Unique constraints on these tables already begin with the same column. The
-- first index is not on every database, production among them.
drop index if exists public.schedule_votes_schedule_id_idx;
drop index if exists public.personal_visit_destinations_journey_idx;

commit;

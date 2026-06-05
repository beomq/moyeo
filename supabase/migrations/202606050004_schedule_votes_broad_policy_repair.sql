DROP POLICY IF EXISTS "schedule_votes_trip_members" ON public.schedule_votes;
DROP POLICY IF EXISTS "schedule_votes_read_trip_members" ON public.schedule_votes;

CREATE POLICY "schedule_votes_read_trip_members" ON public.schedule_votes
  FOR SELECT
  USING (public.is_trip_member(trip_id));

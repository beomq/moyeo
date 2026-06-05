DROP POLICY IF EXISTS "schedule_votes_insert_self" ON public.schedule_votes;
DROP POLICY IF EXISTS "schedule_votes_update_self" ON public.schedule_votes;
DROP POLICY IF EXISTS "schedule_votes_delete_self" ON public.schedule_votes;

CREATE POLICY "schedule_votes_insert_self" ON public.schedule_votes
  FOR INSERT
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_trip_member(trip_id)
    AND EXISTS (
      SELECT 1
      FROM public.schedules AS vote_schedule
      WHERE vote_schedule.id = schedule_votes.schedule_id
        AND vote_schedule.trip_id = schedule_votes.trip_id
        AND vote_schedule.status = 'wishlist'
    )
  );

CREATE POLICY "schedule_votes_update_self" ON public.schedule_votes
  FOR UPDATE
  USING (user_id = auth.uid() AND public.is_trip_member(trip_id))
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_trip_member(trip_id)
    AND EXISTS (
      SELECT 1
      FROM public.schedules AS vote_schedule
      WHERE vote_schedule.id = schedule_votes.schedule_id
        AND vote_schedule.trip_id = schedule_votes.trip_id
        AND vote_schedule.status = 'wishlist'
    )
  );

CREATE POLICY "schedule_votes_delete_self" ON public.schedule_votes
  FOR DELETE
  USING (user_id = auth.uid() AND public.is_trip_member(trip_id));

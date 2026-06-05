DROP POLICY IF EXISTS "place_votes_trip_members" ON public.place_votes;
DROP POLICY IF EXISTS "place_votes_read_trip_members" ON public.place_votes;
DROP POLICY IF EXISTS "place_votes_insert_self" ON public.place_votes;
DROP POLICY IF EXISTS "place_votes_update_self" ON public.place_votes;
DROP POLICY IF EXISTS "place_votes_delete_self" ON public.place_votes;

CREATE POLICY "place_votes_read_trip_members" ON public.place_votes
  FOR SELECT
  USING (public.is_trip_member(trip_id));

CREATE POLICY "place_votes_insert_self" ON public.place_votes
  FOR INSERT
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_trip_member(trip_id)
    AND EXISTS (
      SELECT 1
      FROM public.places AS vote_place
      WHERE vote_place.id = place_votes.place_id
        AND vote_place.trip_id = place_votes.trip_id
        AND vote_place.is_wishlist = true
    )
  );

CREATE POLICY "place_votes_update_self" ON public.place_votes
  FOR UPDATE
  USING (user_id = auth.uid() AND public.is_trip_member(trip_id))
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_trip_member(trip_id)
    AND EXISTS (
      SELECT 1
      FROM public.places AS vote_place
      WHERE vote_place.id = place_votes.place_id
        AND vote_place.trip_id = place_votes.trip_id
        AND vote_place.is_wishlist = true
    )
  );

CREATE POLICY "place_votes_delete_self" ON public.place_votes
  FOR DELETE
  USING (user_id = auth.uid() AND public.is_trip_member(trip_id));

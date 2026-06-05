-- 1. schedules 테이블에 status 컬럼 추가
ALTER TABLE public.schedules
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'confirmed'
  CHECK (status IN ('confirmed', 'wishlist'));

-- 2. schedule_votes 테이블 (가고싶은 장소 투표)
CREATE TABLE IF NOT EXISTS public.schedule_votes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE CASCADE,
  schedule_id uuid NOT NULL REFERENCES public.schedules(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  vote boolean NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(schedule_id, user_id)
);

ALTER TABLE public.schedule_votes ENABLE ROW LEVEL SECURITY;

CREATE INDEX IF NOT EXISTS schedule_votes_trip_id_idx ON public.schedule_votes(trip_id);
CREATE INDEX IF NOT EXISTS schedule_votes_schedule_id_idx ON public.schedule_votes(schedule_id);

DROP POLICY IF EXISTS "schedule_votes_trip_members" ON public.schedule_votes;

CREATE POLICY "schedule_votes_read_trip_members" ON public.schedule_votes
  FOR SELECT
  USING (public.is_trip_member(trip_id));

CREATE POLICY "schedule_votes_insert_self" ON public.schedule_votes
  FOR INSERT
  WITH CHECK (
    user_id = auth.uid()
    AND public.is_trip_member(trip_id)
    AND EXISTS (
      SELECT 1
      FROM public.schedules
      WHERE schedules.id = schedule_votes.schedule_id
        AND schedules.trip_id = schedule_votes.trip_id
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
      FROM public.schedules
      WHERE schedules.id = schedule_votes.schedule_id
        AND schedules.trip_id = schedule_votes.trip_id
    )
  );

CREATE POLICY "schedule_votes_delete_self" ON public.schedule_votes
  FOR DELETE
  USING (user_id = auth.uid() AND public.is_trip_member(trip_id));

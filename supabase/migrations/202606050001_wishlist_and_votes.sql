-- 1. places 테이블에 is_wishlist 컬럼 추가
ALTER TABLE public.places
  ADD COLUMN IF NOT EXISTS is_wishlist boolean NOT NULL DEFAULT false;

-- 2. place_votes 테이블 생성 (가고싶은 장소 투표)
CREATE TABLE IF NOT EXISTS public.place_votes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE CASCADE,
  place_id uuid NOT NULL REFERENCES public.places(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  vote boolean NOT NULL, -- true = 좋아요, false = 별로예요
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(place_id, user_id)
);

ALTER TABLE public.place_votes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "place_votes_trip_members" ON public.place_votes
  FOR ALL USING (public.is_trip_member(trip_id));

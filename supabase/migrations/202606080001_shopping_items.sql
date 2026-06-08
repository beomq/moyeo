-- 사고싶은 물건 위시리스트 (개인별)
CREATE TABLE IF NOT EXISTS public.shopping_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE CASCADE,
  name text NOT NULL,
  category text NOT NULL DEFAULT 'etc',
  target_price numeric,
  actual_price numeric,
  currency text NOT NULL DEFAULT 'JPY',
  memo text,
  is_purchased boolean NOT NULL DEFAULT false,
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS shopping_items_trip_user_idx
  ON public.shopping_items(trip_id, created_by);

ALTER TABLE public.shopping_items ENABLE ROW LEVEL SECURITY;

-- 개인별: 본인이 등록한 물건만 조회/수정/삭제 가능 (단, 여행 멤버여야 함)
CREATE POLICY "shopping_items_select_own" ON public.shopping_items
  FOR SELECT USING (created_by = auth.uid() AND public.is_trip_member(trip_id));

CREATE POLICY "shopping_items_insert_own" ON public.shopping_items
  FOR INSERT WITH CHECK (created_by = auth.uid() AND public.is_trip_member(trip_id));

CREATE POLICY "shopping_items_update_own" ON public.shopping_items
  FOR UPDATE USING (created_by = auth.uid());

CREATE POLICY "shopping_items_delete_own" ON public.shopping_items
  FOR DELETE USING (created_by = auth.uid());

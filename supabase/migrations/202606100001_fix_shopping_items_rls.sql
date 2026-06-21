-- 202606100001_fix_shopping_items_rls.sql
-- 쇼핑 아이템(shopping_items) RLS 정책 완화 (여행 멤버간 공유 및 구매 상태 업데이트 허용)

DROP POLICY IF EXISTS "shopping_items_select_own" ON public.shopping_items;
DROP POLICY IF EXISTS "shopping_items_insert_own" ON public.shopping_items;
DROP POLICY IF EXISTS "shopping_items_update_own" ON public.shopping_items;
DROP POLICY IF EXISTS "shopping_items_delete_own" ON public.shopping_items;

-- 1. 조회: 여행 멤버라면 누구나 다른 멤버가 등록한 아이템도 볼 수 있어야 함
CREATE POLICY "shopping_items_select_member" ON public.shopping_items
  FOR SELECT USING (public.is_trip_member(trip_id));

-- 2. 추가: 본인 계정으로 등록해야 하며, 해당 여행의 멤버여야 함
CREATE POLICY "shopping_items_insert_member" ON public.shopping_items
  FOR INSERT WITH CHECK (created_by = auth.uid() AND public.is_trip_member(trip_id));

-- 3. 수정: 구매 상태 토글 및 실제 구매 가격 업데이트가 동행자 간 자유롭게 가능하도록 허용
CREATE POLICY "shopping_items_update_member" ON public.shopping_items
  FOR UPDATE USING (public.is_trip_member(trip_id));

-- 4. 삭제: 본인이 작성한 상품이거나, 여행의 소유자(owner)인 경우 삭제 가능
CREATE POLICY "shopping_items_delete_owner_or_creator" ON public.shopping_items
  FOR DELETE USING (
    created_by = auth.uid() 
    OR (
      SELECT EXISTS (
        SELECT 1 FROM public.trip_members 
        WHERE trip_members.trip_id = shopping_items.trip_id 
          AND trip_members.user_id = auth.uid() 
          AND trip_members.role = 'owner' 
          AND trip_members.status = 'accepted'
      )
    )
  );

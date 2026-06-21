-- notifications 테이블에 대한 INSERT RLS policy 추가 (여행 멤버만 알림을 등록할 수 있도록 허용)
CREATE POLICY "notifications_insert_member" ON public.notifications
  FOR INSERT WITH CHECK (public.is_trip_member(trip_id));

-- shopping/ 폴터에 대한 storage RLS 정책 추가
-- 쇼핑 아이템 이미지 업로드/조회/삭제 허용

drop policy if exists "trip_storage_shopping_read" on storage.objects;
drop policy if exists "trip_storage_shopping_insert" on storage.objects;
drop policy if exists "trip_storage_shopping_update" on storage.objects;
drop policy if exists "trip_storage_shopping_delete" on storage.objects;

-- 조회: 여행 멤버라면 누구나 shopping/{trip_id}/... 읽기 가능
create policy "trip_storage_shopping_read" on storage.objects for select using (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'shopping'
  and public.is_trip_member((storage.foldername(name))[2]::uuid)
);

-- 업로드: 여행 멤버라면 shopping/{trip_id}/... 에 업로드 가능
create policy "trip_storage_shopping_insert" on storage.objects for insert with check (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'shopping'
  and public.is_trip_member((storage.foldername(name))[2]::uuid)
);

-- 수정: 여행 멤버라면 기존 shopping/{trip_id}/... 객체 수정 가능
create policy "trip_storage_shopping_update" on storage.objects for update with check (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'shopping'
  and public.is_trip_member((storage.foldername(name))[2]::uuid)
);

-- 삭제: 여행 소유자(owner)만 shopping/{trip_id}/... 객체 삭제 가능
create policy "trip_storage_shopping_delete" on storage.objects for delete using (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'shopping'
  and public.trip_role((storage.foldername(name))[2]::uuid) = 'owner'
);

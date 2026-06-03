-- avatars 폴더 밑의 아바타 오브젝트에 대한 스토리지 정책 추가

-- 1. 누구나 프로필 이미지를 읽을 수 있도록 허용 (SELECT)
create policy "avatar_storage_read" on storage.objects for select using (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'avatars'
);

-- 2. 로그인한 사용자가 자신의 폴더에만 프로필 이미지를 업로드할 수 있도록 허용 (INSERT)
create policy "avatar_storage_write" on storage.objects for insert with check (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'avatars'
  and (storage.foldername(name))[2] = auth.uid()::text
);

-- 3. 로그인한 사용자가 자신의 폴더에 있는 프로필 이미지를 수정할 수 있도록 허용 (UPDATE)
create policy "avatar_storage_update" on storage.objects for update with check (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'avatars'
  and (storage.foldername(name))[2] = auth.uid()::text
);

-- 4. 로그인한 사용자가 자신의 폴더에 있는 프로필 이미지를 삭제할 수 있도록 허용 (DELETE)
create policy "avatar_storage_delete" on storage.objects for delete using (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'avatars'
  and (storage.foldername(name))[2] = auth.uid()::text
);

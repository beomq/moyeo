-- 1. is_trip_member 함수를 stable에서 volatile로 변경 (캐싱 문제 해결)
create or replace function public.is_trip_member(p_trip_id uuid)
returns boolean language sql security definer set search_path = public volatile as $$
  select exists (
    select 1 from public.trip_members
    where trip_id = p_trip_id and user_id = auth.uid() and status = 'accepted'
  );
$$;

-- 2. trip_role 함수를 stable에서 volatile로 변경 (캐싱 문제 해결)
create or replace function public.trip_role(p_trip_id uuid)
returns text language sql security definer set search_path = public volatile as $$
  select role::text from public.trip_members
  where trip_id = p_trip_id and user_id = auth.uid() and status = 'accepted'
  limit 1;
$$;

-- 3. trip_members 테이블에 본인 탈퇴(DELETE) 허용 RLS 추가
drop policy if exists "members_delete_self" on public.trip_members;

create policy "members_delete_self"
  on public.trip_members
  for delete
  using (user_id = auth.uid());

-- 4. 커버 이미지(covers/)에 대한 storage SELECT 정책 추가
drop policy if exists "trip_storage_cover_read" on storage.objects;

create policy "trip_storage_cover_read"
  on storage.objects
  for select
  using (
    bucket_id = 'trip-assets'
    and (storage.foldername(name))[1] = 'covers'
  );

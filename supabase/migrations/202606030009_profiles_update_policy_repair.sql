-- 202606030005에서 profiles_update_self 정책을 추가했으나
-- 원격 프로젝트(moyeo)에 정책이 누락된 채 마이그레이션 버전만 기록되어
-- 프로필 UPDATE가 RLS에 막혀 0행만 영향(에러 없이 무음 실패)하는 버그가 있었음.
-- 멱등하게 정책을 재보장한다.
do $$
begin
  if not exists (
    select 1
    from pg_policies
    where schemaname = 'public'
      and tablename = 'profiles'
      and policyname = 'profiles_update_self'
  ) then
    create policy "profiles_update_self"
      on public.profiles
      for update
      using (id = auth.uid())
      with check (id = auth.uid());
  end if;
end $$;

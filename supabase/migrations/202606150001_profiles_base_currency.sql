-- 사용자 전역 기준 통화 설정
-- 마이페이지에서 선택한 기준 통화를 프로필에 저장한다.
-- 기존 profiles self-update 정책(row 단위, auth.uid() = id)이 이 컬럼 업데이트도 커버한다.
alter table public.profiles
  add column if not exists base_currency text not null default 'KRW';

-- profiles 테이블에 updated_at 컬럼 추가
alter table public.profiles add column if not exists updated_at timestamptz;

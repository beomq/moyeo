-- shopping_items 테이블에 이미지 URL 컬럼 추가

ALTER TABLE public.shopping_items
ADD COLUMN IF NOT EXISTS image_url text;

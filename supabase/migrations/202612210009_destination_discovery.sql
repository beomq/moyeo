begin;

-- Editorial order is independent of import order and GeoNames city IDs.
create table private.featured_destinations (
  curated_destination_id uuid primary key,
  iso2 text not null check (iso2 ~ '^[A-Z]{2}$'),
  rank smallint not null check (rank between 1 and 8),
  unique (iso2, rank)
);
alter table private.featured_destinations enable row level security;
revoke all on private.featured_destinations from public, anon, authenticated, service_role;

insert into private.featured_destinations(curated_destination_id, iso2, rank) values
  ('ab94badd-c902-5718-bbe5-9a55a2de97be', 'AE', 1), -- 두바이
  ('7545afa4-0eb2-5a3b-b361-1bc86f5f6f66', 'AE', 2), -- 아부다비
  ('f4633d0c-ca43-5d30-bae2-2b403065f700', 'AL', 1), -- 티라나
  ('cc4e6b94-6b98-59d1-80f9-2974b9e174c8', 'AR', 1), -- 부에노스아이레스
  ('a3e2a5e7-abdb-5a32-86f3-3d17dc07e014', 'AR', 2), -- 멘도사
  ('600602fb-4978-5e38-89c9-8184eb8d4106', 'AT', 1), -- 빈
  ('80da00e2-79ff-51f3-ae81-5a518a21d749', 'AT', 2), -- 잘츠부르크
  ('fb77b025-d46f-56ee-825b-80619deef2d8', 'AT', 3), -- 인스브루크
  ('f177777f-75f0-5b37-b39b-48e2ce4e22ae', 'AU', 1), -- 시드니
  ('97d6cf35-7b02-5512-be30-4aef6d72f8d3', 'AU', 2), -- 멜버른
  ('f83fea38-7aee-5054-9bf4-50801b4e6f64', 'AU', 3), -- 브리즈번
  ('0af286de-9840-5c51-969e-1feac842164f', 'AU', 4), -- 골드코스트
  ('e661e4d2-e21b-53d6-a90b-39c4798f8aa9', 'AU', 5), -- 캔버라
  ('99733dc8-dc9b-57ea-acd7-7bbb88238bef', 'AX', 1), -- 올란드 제도
  ('04793941-fde3-5a3c-a95e-bf77700af246', 'BA', 1), -- 사라예보
  ('cf7df825-6dd1-547a-a6b0-53ebe8e216ab', 'BA', 2), -- 모스타르
  ('3dc012d2-b7dc-5976-a8ed-05333838fdf6', 'BE', 1), -- 브뤼셀
  ('aee8f65a-ea3c-5a7e-b319-e54fd251a665', 'BE', 2), -- 브뤼헤
  ('8b1b4cf1-60ee-538d-8b83-df40ee1011b4', 'BE', 3), -- 헨트
  ('f3dbb307-3120-5268-b78e-cbddcc38fcbd', 'BG', 1), -- 소피아
  ('9e5a4352-ee71-5630-9c07-fa4bb2128b87', 'BG', 2), -- 플로브디프
  ('2f9ed1ec-f4d3-5bdd-905b-16fb7829d20c', 'BN', 1), -- 반다르스리브가완
  ('29c9e1ab-4bf2-5e33-81bf-4da04aaf91bd', 'BO', 1), -- 라파스
  ('3e3e7867-ea06-510a-ac8d-13cd4619d4dd', 'BO', 2), -- 우유니
  ('802682d9-f9e2-5c7d-99d5-bfb9aac26518', 'BR', 1), -- 리우데자네이루
  ('bcd6fe21-bf0b-5687-bda8-d9f96b4ca697', 'BR', 2), -- 상파울루
  ('e8919ab4-a933-5c82-9467-7a033f079b6b', 'CA', 1), -- 밴쿠버
  ('1a1259c4-41c2-56b7-955a-2b613a7830ee', 'CA', 2), -- 토론토
  ('c5cfcd2d-635d-5ef3-a25b-34d39d84f79b', 'CA', 3), -- 몬트리올
  ('9c9b698e-f57a-5aa3-aa59-b51ed90b8fef', 'CA', 4), -- 퀘벡시티
  ('141625e4-a61a-5a74-aab7-6d862599db44', 'CA', 5), -- 밴프
  ('7acb8bf4-d4bc-5dee-bab6-e87d38332c97', 'CA', 6), -- 캘거리
  ('7d80b9a6-cf46-5fa7-859c-96770a962e6b', 'CH', 1), -- 취리히
  ('0c649414-d96c-5bef-8c02-f5ae3e2b3fca', 'CH', 2), -- 인터라켄
  ('e3421b51-0449-5e8d-a8ca-32304a36fdd8', 'CH', 3), -- 루체른
  ('973dcc3d-3b87-5951-be6a-1d17b615c38b', 'CH', 4), -- 제네바
  ('697c9f46-c68a-501d-b4bd-f17e44571b37', 'CH', 5), -- 체르마트
  ('50a7ffb1-d430-56b4-a2dc-1d714da97c4c', 'CL', 1), -- 산티아고
  ('cf0f4017-342e-5b7d-8205-41c7f0c4f2e3', 'CL', 2), -- 발파라이소
  ('242a810c-2ca1-593a-9a91-34005b7e425c', 'CN', 1), -- 상하이
  ('b9f6a587-7101-5f9d-b272-d3dace927168', 'CN', 2), -- 베이징
  ('44fcbd17-d6a8-5049-9a58-8061cce7d34f', 'CN', 3), -- 칭다오
  ('d5d9bc2e-efe1-5df5-8cc4-28b07b4ec3d2', 'CN', 4), -- 광저우
  ('9cb6d555-04a4-55ed-9afe-f20f6ad12f09', 'CN', 5), -- 청두
  ('d2d49ffb-89b7-589f-8569-fdb0fd07cc30', 'CN', 6), -- 시안
  ('a8d13004-0ca0-5688-a21b-68089cac3c61', 'CN', 7), -- 항저우
  ('57e360d1-e20c-5ef1-a49e-e49aea5173f0', 'CN', 8), -- 충칭
  ('a36c1a4a-232a-553b-aed2-8e8766c5d0ea', 'CO', 1), -- 보고타
  ('f5f7a280-5174-506b-9b78-ae00263baf03', 'CO', 2), -- 메데인
  ('c3cf9e20-48bd-5f27-9ca3-0ff693128b69', 'CO', 3), -- 카르타헤나
  ('bde31594-8fb5-599d-b3d3-670c67b41e4f', 'CR', 1), -- 산호세
  ('1b14e831-4380-5a27-b31b-9a052bd8b233', 'CU', 1), -- 아바나
  ('75557cbb-c522-5bee-903f-f53ca4cfd6d6', 'CU', 2), -- 바라데로
  ('84393a0b-d279-5618-8844-502bc33b71fb', 'CZ', 1), -- 프라하
  ('ce856157-212f-50d3-985a-4fada16bc271', 'CZ', 2), -- 체스키크룸로프
  ('efe7ce06-9cdc-534f-8051-c47fe9fa069a', 'DE', 1), -- 베를린
  ('bd22bb07-4a47-5195-855e-51d831942066', 'DE', 2), -- 뮌헨
  ('320167a9-c196-5d6a-988a-a69ff61cc90e', 'DE', 3), -- 프랑크푸르트
  ('0284dc91-cfef-5dbe-a19e-1b4c90c19b2e', 'DE', 4), -- 함부르크
  ('8ab772fd-0279-568a-8e9b-42a3c6ba50eb', 'DE', 5), -- 쾰른
  ('e0bf0d22-ced0-53b7-85bb-b5fdd56523d4', 'DK', 1), -- 코펜하겐
  ('818a9f9b-f9fb-5cad-ae46-a81f8104c4ac', 'DK', 2), -- 오르후스
  ('2989762b-cb9e-5a5e-ba67-b8c68beb8fb7', 'DO', 1), -- 푼타카나
  ('87f11e12-575c-5b92-a999-c84447ee91af', 'DO', 2), -- 산토도밍고
  ('c6ae9479-52f3-53a2-9f1c-9c72a5a910cb', 'EC', 1), -- 키토
  ('569e5478-a616-51b8-b7ff-ced83bf06620', 'EC', 2), -- 쿠엥카
  ('261b7496-2b2f-5de2-8341-e89a2ae9e64c', 'EE', 1), -- 탈린
  ('a71cf53f-d15a-5532-989f-ce903b4b4bed', 'EG', 1), -- 카이로
  ('b81d7629-99f1-5a81-8fa4-13cc803d6a55', 'EG', 2), -- 룩소르
  ('a803c24c-2859-5b65-915d-ac02cf0b6004', 'EG', 3), -- 아스완
  ('e3ea8868-156d-523f-ab1e-39feb85565bd', 'ES', 1), -- 바르셀로나
  ('7ab21450-af13-5cc0-8465-329fb0f4e240', 'ES', 2), -- 마드리드
  ('f2bf2a9f-ebdf-54d1-ac75-cd54b83812a1', 'ES', 3), -- 세비야
  ('c6668bf4-cd2c-52c2-9516-a37929e324ef', 'ES', 4), -- 그라나다
  ('f81ec78d-5572-55c2-be77-b02e821d74e0', 'ES', 5), -- 발렌시아
  ('d0e95ff8-65e3-5221-ace3-7bcb7fba29eb', 'ET', 1), -- 아디스아바바
  ('e47b008f-97cc-52ee-8b79-7fefc5b73597', 'FI', 1), -- 헬싱키
  ('5161078e-3ba8-5b1b-8103-fe4f1afcc169', 'FI', 2), -- 로바니에미
  ('5d9a0d84-28e5-5e77-912c-aec411f26c4e', 'FJ', 1), -- 나디
  ('9b0157b7-9515-5c9a-9e3c-42a747b2cf92', 'FJ', 2), -- 수바
  ('92923c04-61cd-5671-a47d-643ad7ff7d79', 'FR', 1), -- 파리
  ('82814bd7-9f99-5726-b7b6-62116f3e5796', 'FR', 2), -- 니스
  ('825abdbc-c397-58c7-bed0-f0d62b071e94', 'FR', 3), -- 리옹
  ('a5c60167-0fea-52c3-9386-acc9f8b2eebb', 'FR', 4), -- 마르세유
  ('81fd0162-21f4-5a1d-a31c-0d15ab1c7b3d', 'FR', 5), -- 스트라스부르
  ('5a5256e7-d798-5bdf-ac2d-04d061af291d', 'GB', 1), -- 런던
  ('6b85590c-9056-5161-9c69-b576bac16e4a', 'GB', 2), -- 에든버러
  ('84242018-86a8-598f-b8b5-6ca33b7e07e4', 'GB', 3), -- 맨체스터
  ('05bb2a38-bd5a-5fcf-9a64-3aa4f32062a1', 'GB', 4), -- 옥스퍼드
  ('ee67885a-15a7-5a24-a68c-3f1bc7017d3f', 'GR', 1), -- 아테네
  ('28d5e352-dcde-5831-b927-6efd7ff7165d', 'GR', 2), -- 산토리니
  ('0c9f69de-3e93-54cc-a6d6-d91dee2e4585', 'GR', 3), -- 미코노스
  ('5666d8ba-9a58-5589-be1e-9aa26f1cc0a7', 'GT', 1), -- 안티과과테말라
  ('0c3a139d-4deb-5bd9-b863-deb10b3008f6', 'GU', 1), -- 괌
  ('ee631063-25e8-5f7e-92e3-c72c4a16dedd', 'GU', 2), -- 투몬
  ('251795f9-ce24-5a73-8602-8dddd2866b13', 'HK', 1), -- 홍콩
  ('646a1ad8-e9fc-55da-af55-3195100809e2', 'HK', 2), -- 구룡
  ('d96347d7-6c13-5573-8d88-e6a2cdeb8e92', 'HR', 1), -- 두브로브니크
  ('e06e4528-e057-5c34-9f01-e22a9c6c70c3', 'HR', 2), -- 자그레브
  ('7df5ecdc-a5da-5cf6-83bf-1a03ec0c688a', 'HR', 3), -- 스플리트
  ('975f63a3-26ec-5fe1-b63e-8daffcde678c', 'HU', 1), -- 부다페스트
  ('16c0f4d6-f9a4-5fb1-8895-f2b3f9aa89c4', 'ID', 1), -- 자카르타
  ('008b6110-c944-5599-90b0-ff434753ae2b', 'ID', 2), -- 우붓
  ('c9d9beab-a329-5206-bd78-f01ca2047886', 'ID', 3), -- 덴파사르
  ('839759da-cc91-5786-8fd3-5fa80959a551', 'ID', 4), -- 족자카르타
  ('30bc8019-94c8-5f77-abf1-292343291093', 'IE', 1), -- 더블린
  ('4550903c-bda9-5cd7-8cde-8c64b8f9b53a', 'IE', 2), -- 골웨이
  ('36d813bb-abef-57af-aae1-8ce4b2393f82', 'IN', 1), -- 델리
  ('93c88ac7-b101-55f9-8d95-9b9ab031f838', 'IN', 2), -- 아그라
  ('945dc240-7f7e-5509-ab38-d5f98d181467', 'IN', 3), -- 자이푸르
  ('3b8b3648-de5e-5851-af31-82277b2cb788', 'IN', 4), -- 바라나시
  ('ada22217-ad08-5b9a-8c0c-b25325eb89bc', 'IS', 1), -- 레이캬비크
  ('2fd24072-8bfe-5f4e-aa02-7399a394d5b2', 'IT', 1), -- 로마
  ('d93eb153-ab93-56b2-b44f-f821f066c7e1', 'IT', 2), -- 피렌체
  ('87ddf0d2-877a-5a28-ad1f-5688a5e41c34', 'IT', 3), -- 베네치아
  ('54764c6c-aebb-560f-b992-c3a8d397a62b', 'IT', 4), -- 밀라노
  ('eedff5b8-9918-5499-9260-f974c54578e8', 'IT', 5), -- 나폴리
  ('4654fa65-678e-5580-9d9b-4b47c2edb6ce', 'JP', 1), -- 도쿄
  ('8c3a11af-cd7f-50a3-844a-f6de667ef170', 'JP', 2), -- 오사카
  ('22ff35eb-e58f-53ce-b578-7e81a6b9caea', 'JP', 3), -- 교토
  ('8b1c0232-6d67-5f88-9d38-5ce4673c4880', 'JP', 4), -- 후쿠오카
  ('9a2682ab-3885-548f-9bff-29526f0a9187', 'JP', 5), -- 삿포로
  ('33e1efc4-5e16-508f-8a68-2a86b86b10aa', 'JP', 6), -- 나하
  ('cf9cc7d4-1af4-518e-9383-4f7e7d620d42', 'JP', 7), -- 나고야
  ('84b6a023-f7ab-5195-9c29-bc36a7cec1a1', 'JP', 8), -- 요코하마
  ('0fb574a1-408e-5c75-b3b3-934d04a7c2d7', 'KG', 1), -- 비슈케크
  ('215d4934-ee13-524c-bb17-a5297acd393a', 'KH', 1), -- 시엠레아프
  ('fab4c5b2-89d1-56b9-ba2b-7d54f31cfb46', 'KH', 2), -- 프놈펜
  ('25890fb5-2c0c-5abf-8a9e-036b4de3c593', 'KR', 1), -- 서울
  ('42151184-de7e-509a-97e8-c2df5d6a6723', 'KR', 2), -- 부산
  ('adbf7ffa-c6a9-5af6-9ec6-1f05846781ee', 'KR', 3), -- 제주시
  ('dbda14c3-b7a7-5e28-95bc-bdafdbf5ad7f', 'KR', 4), -- 강릉시
  ('39a85ba9-73ea-5bdd-9a29-12c367c07c23', 'KR', 5), -- 경주시
  ('18d90a7a-08f2-5e45-87a0-ab97005555c1', 'KR', 6), -- 전주시
  ('7aa5306c-a785-5b09-bede-e1fca273433d', 'KR', 7), -- 여수시
  ('08044af5-4eda-5013-9630-d0ba8bbc9502', 'KR', 8), -- 인천
  ('b2d0daf3-7a4a-5ec6-8857-ebedac3f250d', 'KZ', 1), -- 알마티
  ('e1c1c75a-a475-5c47-ae82-0c6eee523209', 'KZ', 2), -- 아스타나
  ('eab5496c-1c3f-544a-a6cd-ffb719ee715e', 'LA', 1), -- 루앙프라방
  ('d7b969f4-ed66-5d03-9836-9d032e460da6', 'LA', 2), -- 비엔티안
  ('0b494a02-1a70-508e-ba58-2613c1aa8c4f', 'LA', 3), -- 방비엥
  ('84c6b112-71fc-5b1c-b1d7-261830df9d30', 'LK', 1), -- 콜롬보
  ('231f6cf4-7ca3-572d-b866-1fb6ffff9aa1', 'LK', 2), -- 캔디
  ('434a6aea-bf4d-561f-be28-3d63631724f5', 'LT', 1), -- 빌뉴스
  ('1474fd87-3f9e-511e-8fd9-544b81282bb2', 'LV', 1), -- 리가
  ('105372a5-98b3-5daf-a290-4e890f83a7cb', 'MA', 1), -- 마라케시
  ('59316011-c791-5a59-90ee-99449b1b5be0', 'MA', 2), -- 카사블랑카
  ('3a9b4838-24d1-5ca6-be4e-877700e8876c', 'MA', 3), -- 페스
  ('90a07852-16c3-5b42-9314-46ec50505d1e', 'ME', 1), -- 코토르
  ('bcb50d73-9761-56c3-a1e2-1cf139c5d4ea', 'ME', 2), -- 부드바
  ('d48d0eff-8fbf-56bc-8fe0-4b6b1ecaa2bf', 'MK', 1), -- 스코페
  ('cff6215d-4e8c-55e2-99dd-f543517c5ad2', 'MK', 2), -- 오흐리드
  ('54b613a1-d0f0-598d-8a12-37ed645969d5', 'MM', 1), -- 양곤
  ('7f940fe2-916e-5e7f-8420-12f2cffd3278', 'MM', 2), -- 만달레이
  ('724ca328-61f7-542c-976c-816ad5c9832d', 'MM', 3), -- 바간
  ('8a69550a-2e93-51b3-bfd6-ae729bfc1b72', 'MN', 1), -- 울란바토르
  ('fe416c86-6e79-5453-a04b-0ad373d3fbd5', 'MO', 1), -- 마카오반도
  ('f10cee94-6471-5979-81c0-6a7a8553f878', 'MO', 2), -- 타이파
  ('5a0dda6a-be92-534b-ab08-f7c80681a93b', 'MP', 1), -- 사이판
  ('17331de4-cabd-5851-a15e-409d093ded46', 'MX', 1), -- 멕시코시티
  ('29dcd6c3-546b-509d-b747-1c3faa2c44f5', 'MX', 2), -- 칸쿤
  ('b8a50ba3-bb7f-5523-aaa6-877ef6ee11b7', 'MX', 3), -- 과달라하라
  ('2271bd2b-1333-5aeb-987c-188121f37fe8', 'MX', 4), -- 오아하카
  ('8404efca-3bd5-5d11-8606-f4d31982b063', 'MY', 1), -- 쿠알라룸푸르
  ('db687fd5-9bb4-565e-a685-2b339666c613', 'MY', 2), -- 코타키나발루
  ('e7538d82-ac5d-5d46-b4e1-dc5b6ca04565', 'MY', 3), -- 말라카
  ('08ff1e8d-c704-51f7-a871-33d294a8b3fd', 'NL', 1), -- 암스테르담
  ('e1a281bb-c1bc-5b51-8d11-78e516a14218', 'NL', 2), -- 로테르담
  ('d9181eb1-34d3-5a44-9298-94b945994f77', 'NL', 3), -- 헤이그
  ('2d6e4844-2fcd-5be7-8f5d-247aa53320a2', 'NO', 1), -- 오슬로
  ('8b682581-3f5c-544c-bb12-0003779b3676', 'NO', 2), -- 베르겐
  ('0f0419dd-2e31-5448-b1ba-03f2c8a559a0', 'NO', 3), -- 트롬쇠
  ('07faf0e1-1548-55c5-9102-3e10726ba807', 'NP', 1), -- 카트만두
  ('0d9c479e-2346-580d-a215-0cf054881261', 'NP', 2), -- 포카라
  ('6ee06fc0-f108-5b2d-91de-da7ebbf73b67', 'NZ', 1), -- 오클랜드
  ('eb05af8a-239f-558d-8178-174d1546b5c5', 'NZ', 2), -- 퀸스타운
  ('73ee95bf-2707-54f1-be9c-f94403239107', 'NZ', 3), -- 크라이스트처치
  ('5a283071-f38d-516f-8dc5-1c269fb1473a', 'NZ', 4), -- 웰링턴
  ('51c87c20-c47c-5122-bb23-542496acfa0d', 'PA', 1), -- 파나마시티
  ('7eee960e-e865-57db-a7a4-5c9f1e8f4948', 'PE', 1), -- 리마
  ('320d5192-6d8b-56cb-aee4-545e33aa0c0f', 'PE', 2), -- 쿠스코
  ('aac8752d-9719-5b6d-8e71-35c4fc8ad27b', 'PE', 3), -- 마추픽추
  ('3385bba1-6468-57d5-8cc6-e7cf4e47811b', 'PH', 1), -- 세부시티
  ('c9ee177e-8b54-5534-9b3e-d54a64bcd868', 'PH', 2), -- 마닐라
  ('90016964-a6e1-5f21-901f-ecee99c9dd13', 'PH', 3), -- 보라카이
  ('a004507e-0282-56bf-9346-de2c5412776a', 'PH', 4), -- 보홀
  ('d8383e24-556c-5861-9473-da13f6de55c7', 'PL', 1), -- 바르샤바
  ('f01953f3-e869-5af8-a4c3-3d3f377b1a46', 'PL', 2), -- 크라쿠프
  ('2e01bb20-cf9f-5c1b-a02b-d82a02d8005e', 'PL', 3), -- 그단스크
  ('1bf7c817-a6bd-5b55-a844-3b39bb2421ca', 'PT', 1), -- 리스본
  ('7b9718fc-2800-59b3-9029-f63cc8bfa930', 'PT', 2), -- 포르투
  ('736fb938-0670-568b-8b03-f81aa67368f0', 'PT', 3), -- 신트라
  ('856cad39-9089-5eee-a2ab-6ccb10b40469', 'PW', 1), -- 코로르
  ('cebe1613-7c5b-584d-acd4-b836b7a495f2', 'QA', 1), -- 도하
  ('3672588c-3a4c-5055-8629-424aa3a64b63', 'RO', 1), -- 부쿠레슈티
  ('88e1992a-0a49-549c-a06d-60024ed76054', 'RO', 2), -- 브라쇼브
  ('c59c3f8c-5865-5376-9e20-734d18416345', 'RS', 1), -- 베오그라드
  ('ee420455-8da5-5f18-b857-2102ed6edab6', 'SE', 1), -- 스톡홀름
  ('4cedb277-d176-5164-abe9-b4ae130f0ccf', 'SE', 2), -- 예테보리
  ('3a3359d8-c80e-5c26-81a2-76e981aaf6a0', 'SG', 1), -- 싱가포르 도심
  ('727f4401-e13a-5390-b68f-8404bbfb2d8d', 'SG', 2), -- 센토사
  ('147cb02f-c5b6-5176-bda2-46effaf41f5b', 'SI', 1), -- 류블랴나
  ('1a4f56d6-7db1-58a2-bc62-2d39af8cc50d', 'SI', 2), -- 블레드
  ('92ebe744-48c4-5420-9b4c-fb82f874748b', 'SK', 1), -- 브라티슬라바
  ('23fb7584-454e-5c1c-9e2b-fc275996cc44', 'TH', 1), -- 방콕
  ('a8826b57-a6f2-5512-bf79-ee01424e4f8a', 'TH', 2), -- 치앙마이
  ('bca1d228-3803-58ad-ad83-43bbba69895d', 'TH', 3), -- 푸껫
  ('b63781c5-f323-5193-8453-ee6341917da9', 'TH', 4), -- 파타야
  ('c4b78bb6-3b3b-512c-b0b0-3e0d80b661a4', 'TH', 5), -- 끄라비
  ('c47b3803-978c-5003-aac3-9f9e9ead6de6', 'TM', 1), -- 아시가바트
  ('31231864-21f5-5362-8ed8-4cda4f1e92d1', 'TR', 1), -- 이스탄불
  ('9ca9e5c6-1216-5b9a-b264-0205660f6d27', 'TR', 2), -- 카파도키아
  ('0735c262-ec6e-5e0c-98bf-3dd412a58899', 'TR', 3), -- 안탈리아
  ('8c2abb8f-b515-52b3-ab2a-123ec590069c', 'TR', 4), -- 앙카라
  ('61fe629e-24ad-5a26-b95b-3d5ff30ae398', 'TW', 1), -- 타이베이
  ('ef04cebc-db69-5509-bfee-dd33c4c464ae', 'TW', 2), -- 가오슝
  ('0a5074e5-cca7-5dd5-b451-c87b7cd981f2', 'TW', 3), -- 타이중
  ('a1af456e-8a67-53b3-b1c0-626e3875ccd9', 'TW', 4), -- 타이난
  ('5a482559-06d9-5d5e-b7cb-11d01a5a727a', 'TW', 5), -- 지우펀
  ('b2eafe7e-44a8-5343-9e65-098464578eac', 'US', 1), -- 뉴욕시
  ('d03410c1-f9bb-5bb9-a0df-1380f4f1f5e2', 'US', 2), -- 로스앤젤레스
  ('f04e3179-0251-5590-a0dc-2714645005c2', 'US', 3), -- 샌프란시스코
  ('422037a1-7080-5eec-871f-81971b6a04f9', 'US', 4), -- 라스베이거스
  ('0457a4da-7e5b-55c8-816f-fbd5cd1230e3', 'US', 5), -- 호놀룰루
  ('b4880fb8-2938-5eba-b8a8-6b86c7851ee0', 'US', 6), -- 시애틀
  ('188fbc5a-ca6e-5662-b7ce-1ba499f7eca8', 'US', 7), -- 시카고
  ('3649b8e5-9295-5a67-bf03-305ddf7d92af', 'US', 8), -- 보스턴
  ('5e3d1edb-c9d0-53f6-ac68-b0b2796f2b5c', 'UY', 1), -- 몬테비데오
  ('3c384293-ab31-5f03-8c47-afd88407721c', 'UZ', 1), -- 타슈켄트
  ('c6db7676-c94e-5843-bc26-1b79d12bced2', 'UZ', 2), -- 사마르칸트
  ('6e880201-59da-587c-b5e9-32a642b7f8f1', 'UZ', 3), -- 부하라
  ('c8832c29-ad0c-54a6-a437-c4abdff52212', 'VN', 1), -- 다낭
  ('9b503977-18f1-54dc-9e34-2790ba3db51f', 'VN', 2), -- 하노이
  ('edad8f70-85ba-5bac-ac67-ce12428ad589', 'VN', 3), -- 호찌민시
  ('afbfcdba-9c2a-501f-902b-8fdaa43894c2', 'VN', 4), -- 나트랑
  ('ab762a7f-8d86-5437-a230-43fe8572c0dd', 'VN', 5), -- 호이안
  ('60a277a9-8f30-5d3d-8471-4f8ab83cdca2', 'VN', 6), -- 푸꾸옥
  ('2dd5b182-4401-59da-afbe-b14c92d64c77', 'ZA', 1), -- 케이프타운
  ('88dbf537-8f29-5b57-b14f-1a3ece511b5a', 'ZA', 2); -- 요하네스버그

-- The resolver never reads aliases, editorial ranks or personal records.
create role destination_resolver_20261221 nologin noinherit nobypassrls;
create role destination_search_20261221 nologin noinherit nobypassrls;
grant destination_resolver_20261221, destination_search_20261221 to postgres;
grant usage on schema public, private to destination_resolver_20261221, destination_search_20261221;

-- Bind auth.uid at definition time without granting access to the auth schema.
create function private.destination_actor() returns uuid
language sql stable security invoker set search_path = pg_catalog
return auth.uid();
revoke all on function private.destination_actor() from public, anon, authenticated, service_role;
grant execute on function private.destination_actor() to destination_resolver_20261221, destination_search_20261221;

grant select (city_id, country_iso2, name_ko, name_ascii, default_currency, entity_type, timezone_scope)
  on public.curated_destination_catalog to destination_resolver_20261221, destination_search_20261221;
grant select (city_id, country_iso2, admin1_code, admin1_name, latitude, longitude, timezone, population)
  on public.city_catalog to destination_resolver_20261221, destination_search_20261221;
create policy destination_curated_read on public.curated_destination_catalog
  for select to destination_resolver_20261221, destination_search_20261221
  using ((select private.destination_actor()) is not null);
create policy destination_city_read on public.city_catalog
  for select to destination_resolver_20261221, destination_search_20261221
  using (city_id in (select c.city_id from public.curated_destination_catalog c));

grant select (curated_destination_id) on public.curated_destination_catalog to destination_search_20261221;
grant select (curated_destination_id, iso2, rank) on private.featured_destinations to destination_search_20261221;
grant select (city_id, normalized_alias) on public.city_aliases to destination_search_20261221;
create policy destination_featured_read on private.featured_destinations for select to destination_search_20261221
  using ((select private.destination_actor()) is not null);
create policy destination_alias_read on public.city_aliases for select to destination_search_20261221
  using (city_id in (select c.city_id from public.curated_destination_catalog c));

grant select (id, owner_id) on public.personal_visit_journeys to destination_search_20261221;
grant select (journey_id, visit_kind, city_id_snapshot) on public.personal_visit_destinations to destination_search_20261221;
grant select (city_id, owner_id, undated_visit_count) on public.personal_quick_city_visits to destination_search_20261221;
create policy destination_own_journeys on public.personal_visit_journeys for select to destination_search_20261221
  using (owner_id = (select private.destination_actor()));
create policy destination_own_visited on public.personal_visit_destinations for select to destination_search_20261221
  using (visit_kind = 'visited' and journey_id in (
    select j.id from public.personal_visit_journeys j where j.owner_id = (select private.destination_actor())
  ));
create policy destination_own_quick on public.personal_quick_city_visits for select to destination_search_20261221
  using (owner_id = (select private.destination_actor()));

create view private.destination_metadata with (security_invoker = true) as
select d.city_id, d.country_iso2, c.admin1_code, c.admin1_name,
       d.name_ko as name, d.name_ascii, c.latitude, c.longitude,
       c.timezone, c.population, c.population as next_after_population,
       d.city_id as next_after_city_id, d.default_currency, d.entity_type, d.timezone_scope
from public.curated_destination_catalog d
join public.city_catalog c using (city_id, country_iso2);
revoke all on private.destination_metadata from public, anon, authenticated, service_role;
grant select on private.destination_metadata to destination_resolver_20261221, destination_search_20261221;

create function public.resolve_destination_ids(p_city_ids uuid[])
returns setof private.destination_metadata
language plpgsql stable security definer set search_path = pg_catalog as $$
begin
  if private.destination_actor() is null then raise exception 'not_authenticated'; end if;
  if p_city_ids is null or cardinality(p_city_ids) not between 1 and 100
    or array_ndims(p_city_ids) <> 1 or array_position(p_city_ids, null) is not null then
    raise exception 'city_ids_invalid';
  end if;
  return query select d.* from private.destination_metadata d
    where d.city_id = any(p_city_ids) order by array_position(p_city_ids, d.city_id);
end;
$$;

create function private.destination_term(value text) returns text
language sql immutable strict parallel safe set search_path = pg_catalog as $$
  select regexp_replace(lower(normalize(value, NFKC)), '[[:space:]]+', '', 'g')
$$;
revoke all on function private.destination_term(text) from public, anon, authenticated, service_role;
grant execute on function private.destination_term(text) to destination_search_20261221;

create function public.discover_destinations(
  p_country_iso2 text default null, p_query text default null,
  p_cursor jsonb default null, p_limit integer default 30
) returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare
  actor uuid := private.destination_actor();
  country text := upper(btrim(p_country_iso2));
  term text := private.destination_term(coalesce(p_query, ''));
  result jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_limit is null or p_limit not between 1 and 30 then raise exception 'limit_invalid'; end if;
  if (term = '' and country is null) or btrim(p_country_iso2) !~ '^[A-Za-z]{2}$' then
    raise exception 'country_iso2_invalid';
  end if;
  if length(term) > 100 then raise exception 'query_invalid'; end if;
  if term = '' and p_cursor is not null then raise exception 'cursor_invalid'; end if;

  with candidates as (
    select d.city_id, d.name_ko, d.name_ascii, coalesce(f.rank, 9) as priority
    from public.curated_destination_catalog d
    left join private.featured_destinations f
      on f.curated_destination_id = d.curated_destination_id and f.iso2 = d.country_iso2
    where (country is null or d.country_iso2 = country)
      and (term <> '' or f.rank is not null)
  ), matches as (
    select d.city_id, d.priority, private.destination_term(d.name_ko) as label,
      case when term = '' then 0 else (
        select min(case when v = term then 0 when starts_with(v, term) then 1 else 2 end)
        from (
          select private.destination_term(d.name_ko) as v
          union all select private.destination_term(d.name_ascii)
          union all select private.destination_term(a.normalized_alias)
            from public.city_aliases a where a.city_id = d.city_id
        ) names where strpos(v, term) > 0
      ) end as score
    from candidates d
  ), ranked as materialized (
    -- Priority 9 follows every editorial rank. Requiring the full anchor to
    -- still exist rejects stale/tampered cursors without trusting JSON casts.
    select city_id, score, priority, label,
           jsonb_build_array(country, term, score, priority, label, city_id) as token
    from matches where score is not null
  ), anchor as (
    select * from ranked where token = p_cursor
  ), windowed as (
    select r.* from ranked r left join anchor a on true
    where p_cursor is null or (r.score,r.priority,r.label,r.city_id) >
                              (a.score,a.priority,a.label,a.city_id)
    order by r.score,r.priority,r.label,r.city_id limit p_limit + 1
  ), page as (
    select w.*, row_number() over (order by score,priority,label,city_id) as ordinal
    from windowed w
  )
  select jsonb_build_object(
    'rows', coalesce(jsonb_agg(to_jsonb(d) || jsonb_build_object('personal_visit_count',
      (select count(distinct j.id) from public.personal_visit_journeys j
       join public.personal_visit_destinations v on v.journey_id = j.id
       where j.owner_id = actor and v.visit_kind = 'visited' and v.city_id_snapshot = d.city_id)
      + coalesce((select q.undated_visit_count from public.personal_quick_city_visits q
                  where q.owner_id = actor and q.city_id = d.city_id), 0)
    ) order by p.ordinal), '[]'::jsonb),
    'next', case when term <> '' and exists (select from page where ordinal > p_limit)
                 then (select token from page where ordinal = p_limit) end
  ) into result
  from page p join private.destination_metadata d using (city_id)
  where p.ordinal <= p_limit
  having p_cursor is null or exists (select from anchor);
  if result is null then raise exception 'cursor_invalid'; end if;
  return result;
end;
$$;

grant create on schema public to destination_resolver_20261221, destination_search_20261221;
alter function public.resolve_destination_ids(uuid[]) owner to destination_resolver_20261221;
alter function public.discover_destinations(text,text,jsonb,integer) owner to destination_search_20261221;
revoke create on schema public from destination_resolver_20261221, destination_search_20261221;
revoke all on function public.resolve_destination_ids(uuid[]),
  public.discover_destinations(text,text,jsonb,integer) from public, anon, authenticated, service_role;
grant execute on function public.resolve_destination_ids(uuid[]),
  public.discover_destinations(text,text,jsonb,integer) to authenticated;

commit;

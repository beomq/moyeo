# 모여행(moyeo) — 제품 요구사항 정의서 (PRD v2)

> 동행들과 일정·장소·경비·사진을 함께 기록하고 정산하는 그룹 여행 플래너
> 작성 기준일: **2026-06-10** · 대상 버전: **현재 운영 중(PWA) + Flutter 네이티브 전환 준비**
> 선행 문서: `여행관리앱_기획서_v1.md`(설계 리뷰 중심). 본 문서는 **실제 구현된 제품 상태**를 기준으로 재정의한 PRD입니다.

---

## 0. 문서 목적과 범위

이 PRD는 다음을 위해 작성됩니다.

- 현재 운영 중인 PWA의 **실제 기능 명세를 단일 진실(source of truth)로 정리**
- v1 기획서 이후 추가된 기능(공금/회비 정산, 위시리스트 투표, 알림 센터/푸시, 날씨·환율 대시보드, 쇼핑 리스트)을 반영
- **Flutter 네이티브 전환**의 요구사항 기준선 제공

| 구분 | 포함 | 제외 |
|------|------|------|
| 범위 | 그룹 여행 계획·기록·정산 전 기능, PWA, 백엔드(Supabase) | 항공/숙소 예약 중개, 결제 대행(PG), 소셜 피드 |

---

## 1. 제품 개요

### 1.1 한 줄 정의
**모여행**은 여러 명이 함께 가는 여행에서 흩어지기 쉬운 **일정·장소·돈·사진**을 한곳에 모으고, 여행이 끝나면 **누가 누구에게 얼마를 보내야 하는지까지 자동 계산**해 주는 모바일 우선 협업 도구다.

### 1.2 해결하는 문제
| 문제 | 기존 방식의 한계 | 모여행의 해결 |
|------|-----------------|----------------|
| 일정이 카톡·메모·캡처로 흩어짐 | 누가 무엇을 정했는지 추적 불가 | 여행별 공유 일정/장소/투표 |
| "가고 싶은 곳" 의견 취합 | 단톡방에서 묻혀버림 | 위시리스트 + 좋아요/별로 투표 |
| 해외여행 정산 지옥 | 외화·공금·개인돈 뒤섞여 계산 불가 | 환율 자동 환산 + 공금/개인 분리 + 송금 최소화 |
| 사진이 각자 폰에 흩어짐 | 모으기 번거롭고 용량 큼 | 공동 앨범 + 3단 압축 티어로 저비용 보관 |
| 출발 직전 정보 확인 | 날씨·환율 따로 검색 | 대시보드에서 1초 확인 |

### 1.3 타깃 사용자
- **1차**: 2~8인 규모로 **해외(주로 일본)·국내 자유여행**을 가는 20~30대 친구/가족 그룹
- **페르소나**
  - *총무(owner)*: 여행 만들고 멤버 초대, 공금 관리, 일정 확정
  - *동행(editor)*: 장소 추가·투표, 본인 경비 기록, 사진 업로드
  - *조용한 참가자(viewer)*: 일정만 보고 따라다님

### 1.4 핵심 가치 제안
1. **설치 마찰 0** — 카톡 링크 한 번으로 합류(PWA). 한국의 링크 공유 문화에 최적화
2. **정산이 진짜 끝남** — 외화·공금·개인돈을 구분해 기준통화로 환산하고 송금 횟수를 최소화
3. **모바일 네이티브급 경험** — 하단 탭, 빠른 탭 전환 캐싱, 오프라인 조회

---

## 2. 성공 지표 (KPI)

| 분류 | 지표 | 목표(가설) |
|------|------|-----------|
| 활성화 | 여행 생성 후 멤버 2명 이상 합류 비율 | ≥ 60% |
| 핵심 행동 | 여행당 경비 5건 이상 기록 비율 | ≥ 50% |
| 정산 완료 | 정산판 "완료" 처리된 여행 비율 | ≥ 40% |
| 리텐션 | 여행 종료 후 사진/정산 재방문(7일) | ≥ 30% |
| 성능 | 탭 전환 체감 지연 | < 300ms (캐시 적중 시) |
| 안정성 | 푸시 도달률(네이티브 전환 후) | ≥ 95% |

---

## 3. 사용자 역할 & 권한 모델

여행 단위로 멤버십(`trip_members`)을 가지며, 역할은 3종이다.

| 역할 | 여행 삭제/멤버 관리 | 일정·장소·경비 생성 | 수정/삭제 | 조회 |
|------|:-:|:-:|:-:|:-:|
| **owner** | ✅ | ✅ | 전체 | ✅ |
| **editor** | ❌ | ✅ | 본인 생성분만 | ✅ |
| **viewer** | ❌ | ❌ | ❌ | ✅ |

- 초대 링크로 합류 시 **기본 `viewer`**, owner가 멤버 목록에서 `editor`로 승격
- `status`: `pending`(승인 대기) / `accepted`(활동)
- **공금/총무 개념**: 공금(shared) 등록·회비 충전은 사실상 총무(owner) 주도로 운용. 일반 멤버는 개인 지출 기록 중심
- 권한은 **Postgres RLS**로 강제. 멤버십·역할 판정은 `is_trip_member(trip_id)` / `trip_role(trip_id)` **SECURITY DEFINER** 헬퍼로 재귀 차단

---

## 4. 정보 구조 & 화면 (라우팅)

```
/login                              로그인 (Google OAuth / Magic Link, Kakao 예정)
/trips                              내 여행 목록
/trips/new                          새 여행 생성
/mypage                             마이페이지 (프로필, 로그아웃, 전체 경비 환율 요약)

/trips/[tripId]                     여행 홈 (대시보드: 날씨·환율·요약)
/trips/[tripId]/schedule            일정 (날짜별, 순서 정렬, 확정/위시 상태)
/trips/[tripId]/schedule/[id]       일정 상세
/trips/[tripId]/places              장소 / 위시리스트(투표) / 쇼핑 리스트
/trips/[tripId]/places/[id]         장소·위시 상세
/trips/[tripId]/expenses            경비 목록 + 정산판
/trips/[tripId]/expenses/[id]       경비 상세 (분할 방식 지정)
/trips/[tripId]/photos              사진 (그룹 보기, 3단 티어)
/trips/[tripId]/map                 지도 (Leaflet 마커 + 경로 외부 링크)
/trips/[tripId]/settings            설정 (멤버 관리, 초대 링크)
/trips/invite/[token]               초대 수락
```

- **모바일 하단 탭**: `홈 · 일정 · 장소 · 경비 · 사진`
- 마이페이지/알림 센터는 상단 진입
- **탭 전환은 TanStack Query 캐싱**으로 즉시 렌더(stale-while-revalidate)

---

## 5. 기능 요구사항 (상세)

표기: **P0** 필수 · **P1** 중요 · **P2** 후순위

### 5.1 인증 & 온보딩 — P0
- Supabase Auth 기반 **Google OAuth**, **Magic Link(이메일 OTP)** 로그인
- `handle_new_user` 트리거로 로그인 시 `profiles` 자동 생성(이메일/이름/아바타)
- 미인증 사용자는 공개 경로 외 접근 시 `/login` 리다이렉트(미들웨어)
- 프로필 편집(이름·아바타). 아바타는 Storage 업로드 후 **signed URL**로 노출
- (네이티브) Kakao 로그인 + OAuth 딥링크 — **P1**

**수용 기준**
- 신규 로그인 시 별도 가입 단계 없이 즉시 여행 목록 진입
- 아바타 변경이 모든 멤버 화면에 반영(서명 URL 맵 사용)

### 5.2 여행 관리 & 멤버 초대 — P0
- 여행 생성: 제목, 시작일/종료일, 설명, 대표 이미지(선택), **기준통화(base_currency)**
- 여행 목록: 참여 중인 모든 여행. 진행/예정/종료 구분
- **초대**: 여행 생성 후 활성화. owner가 초대 링크 생성 → 카톡 공유
  - 토큰: 추측 불가(`gen_random_bytes`)
  - `expires_at` + `max_uses` + `is_active` 동시 적용
  - 합류 처리는 **`accept-invite` Edge Function**에서 원자적으로(토큰 검증 → 만료/사용횟수 확인 → 멤버 insert → used_count++)
  - 합류 기본 역할 **viewer**, owner가 승격
- 멤버 관리(설정): 역할 변경, 내보내기, **여행 나가기(leave)**

**수용 기준**
- 만료/한도 초과/비활성 토큰은 합류 거부 + 사유 안내
- 링크 유출되어도 viewer 권한이라 데이터 변조 불가

### 5.3 일정(Schedule) — P0
- 날짜별 일정 카드. **시작/종료 시간은 선택(Nullable)** — 예약 건만 시간 입력
- **순서 정렬(`sort_order`)**: 시간 없이 드래그/순서값으로 하루 동선 정렬
- 일정 ↔ 장소 연결(`place_id`, nullable)
- **상태(status)**: `confirmed`(확정) / `wishlist`(가고 싶은 후보)
- **일정 투표(`schedule_votes`)**: 멤버별 좋아요/별로(boolean), 1인 1표(UNIQUE), 수정·취소 가능
- 일정 카드에 연결 경비 요약 표시
- 날짜 이동·편집 모드, 초기 렌더 깜빡임 제거(lazy initializer)

**수용 기준**
- 시간 미입력 일정도 순서대로 안정 정렬
- 투표 변경이 즉시 집계에 반영, 새로고침 후에도 유지

### 5.4 장소(Places) & 위시리스트 — P0
- 장소: 이름, 주소, **위도/경도(경로용)**, 카테고리(공항·숙소·식당·카페·랜드마크·쇼핑·교통·기타), 메모, 리뷰
- **Google Places 검색 연동**(`google-places` Edge Function + `/api/places/search`, `/api/places/photo`): 이름으로 검색해 좌표·사진 자동 채움
- **위시리스트(`is_wishlist`)**: "가고 싶은 곳" 후보 풀
  - **장소 투표(`place_votes`)**: 좋아요/별로, 1인 1표, 썸네일·메모 함께 표시
  - 세그먼트 토글로 확정/위시 전환
- 장소 상세: 연결된 사진 그리드 + 장소명이 포함된 경비 누적 합계
- 장소 평점(`place_ratings`) — **P1**

**수용 기준**
- 위시 카드 탭/스크롤 정상 동작(Scaffold 중첩 등 레이아웃 버그 없음)
- 메모는 내부 마커(coverImage 등) 제거 후 사람이 읽는 텍스트만 노출

### 5.5 쇼핑 리스트(사고 싶은 물건) — P1
- **개인별** 위시 품목(`shopping_items`): 이름, 카테고리, 목표가/실제가, 통화(기본 JPY), 메모, 구매 여부
- RLS: **본인이 등록한 것만** 조회/수정/삭제(여행 멤버 한정)

**수용 기준**: 다른 멤버의 쇼핑 리스트는 보이지 않음

### 5.6 경비 & 정산(Settlement) — P0 ★ 핵심
복합 정산 모델. 외화·공금·개인돈을 구분해 **기준통화 환산값을 단일 소스**로 집계한다.

**경비 속성(`expenses`)**
- 금액: `total_amount` + `currency` + **`fx_rate`** → **`amount_base`**(기준통화 환산, 정산의 정답값)
- `paidBy`(결제자), `expenseDate`, `memo`, `scheduleId`(연결)
- **분할 방식(`splitType`)**: `equal`(N빵) / `item`(항목별)
- **결제 주체(`payerType`)**: `shared`(공금) / `individual`(개인)
- **용도(`usageType`)**: `shared`(공동) / `individual`(개인 용도)
- **결제 수단(`payMethod`)**: `cash` / `card`
- **회비 충전(`isDeposit`)**: 공금에 돈을 채우는 입금 건
- **정산 상태(`settlementStatus`)**: `unsplit`(미분할) / `unsettled`(미정산) / `settled`(완료)

**분할 모델**
- **균등(N빵)**: `splitEqualInBase()` — 기준통화로 1/N, **반올림 잔여는 결제자 부담**
- **항목별**: `expense_items` + `expense_item_members`로 각 항목을 함께 쓴 멤버 지정
- 정산 단일 소스: `expense_participants`(userId, amount, isSettled)

**정산 계산 규칙(`settlement.ts`)**
- **정산 제외 대상**: 공금 결제(`payerType=shared`), 회비 충전(`isDeposit`), 개인 용도(`usageType=individual`)
  → 이들은 멤버 간 채무 계산에 넣지 않음
- 멤버별 `paid`(낸 돈) − `owedShare`(부담 몫) = **`net`**
- **송금 최소화**: `buildSettlementTransfers()` — 채권/채무를 그리디 매칭해 송금 건수 최소화
- 마이페이지: 전체 여행 경비를 **KRW 환산**으로 합산(fetchKrwRates + convertBaseToKrw)

**영수증 OCR — P1**
- 영수증 업로드 → **`ocr-receipt` Edge Function**(Google Vision) → 금액/날짜/상호 후보 추출 → 폼 자동 채움
- `ocr_text` 보관, 재실행 방지

**수용 기준**
- 엔화·원화 혼합 지출도 기준통화 합계가 일관
- 공금/회비/개인 용도 건이 N빵 채무에 섞이지 않음
- 정산판이 "A→B 송금 N원" 형태로 최소 횟수 제시

### 5.7 사진(Photos) — P0
- **업로드 파이프라인**: ① EXIF 먼저 읽기(exifr, 촬영일·GPS) → ② HEIC 디코드(heic2any) → ③ 1920px WebP(compressed) → ④ 400px WebP(thumbnail) → ⑤ 3종 업로드
- **3단 티어**
  | 버전 | 용도 | 보관 |
  |------|------|------|
  | thumbnail(400px) | 그리드 | 영구 |
  | compressed(1920px) | 상세·압축 다운로드 | 영구 |
  | original | 원본 다운로드 | **업로드 후 3일** |
- 화면 표시는 **항상 thumbnail/compressed만** 호출(egress 최소화)
- 다운로드 시에만 원본/압축 선택. 원본은 3일 이내만
- **원본 정리**: `cleanup-originals` Edge Function(스케줄)로 만료 원본 삭제
- 태깅: 장소/일정 연결(선택), `taken_at`(EXIF→없으면 업로드일)
- **그룹 보기**: 날짜/장소/일정/업로더별
- **성능**: 사진 데이터는 **별도 API 엔드포인트(`/api/trips/[tripId]/photos`)로 lazy load** — 워크스페이스 초기 로드와 분리
- ZIP 일괄 다운로드 제외

**수용 기준**: HEIC 업로드 시 촬영일 보존, 그리드에서 원본 호출 0건

### 5.8 지도 & 경로 — P1
- Leaflet + OSM 무료 타일로 장소 마커 표시
- 날짜 선택 → 좌표 있는 일정만 순서대로 추출 → **좌표 기반 Google Maps 경로 URL**(외부 길찾기)
- 경유지 9개 한계 고려, 이동수단 선택(도보/대중교통/자동차)

### 5.9 대시보드(여행 홈) — P1
- **날씨 카드**: 여행지 **내일 예보**(Open-Meteo)
- **환율 카드**: 기준통화 ↔ 여행지 통화 현재 환율
- 여행 요약(일정 수, 경비 합계, 멤버), 다음 일정

### 5.10 알림(Notifications) — P1
- **인앱 알림 센터(`notifications`)**: 본인 알림만 조회/읽음/삭제
  - `dedupe_key` UNIQUE — **같은 알림 중복 시 최신으로 대체**
  - INSERT는 service-role(Edge/서버)만 — 클라이언트 직접 insert 불가
- **웹 푸시**: VAPID 기반(`push_subscriptions` + `send-push` Edge Function)
- 알림 트리거(예): 멤버 합류, 일정/투표 변경, 경비 추가, 정산 요청
- (네이티브) **FCM/APNs 전환** — iOS 웹푸시 불안정 해소가 네이티브 전환의 핵심 명분 — **P0(전환 시)**

### 5.11 PWA / 플랫폼 — P0
- manifest, **service worker(조회 캐시)** — 단, RSC/네비게이션 요청은 캐싱 제외(페이지 이동 실패 방지)
- 홈 화면 추가, 모바일 최적화, 오프라인 조회(쓰기 제외)

---

## 6. 데이터 모델 (현재 스키마 요약)

```
profiles            id(=auth.uid), email, name, avatar_url
trips               id, title, start_date, end_date, description,
                    base_currency, gphotos_album_url?, created_by
trip_members        trip_id, user_id, role(owner|editor|viewer),
                    status(pending|accepted)  · UNIQUE(trip_id,user_id)
trip_invites        trip_id, token, email?, role(def viewer),
                    expires_at, max_uses, used_count, is_active

schedules           trip_id, place_id?, title, description,
                    start_at?, end_at?, sort_order,
                    status(confirmed|wishlist), created_by
schedule_votes      trip_id, schedule_id, user_id, vote(bool)  · UNIQUE(schedule_id,user_id)

places              trip_id, name, address, lat, lng, category,
                    memo, review, is_wishlist
place_votes         trip_id, place_id, user_id, vote(bool)  · UNIQUE(place_id,user_id)
place_ratings       place_id, user_id, rating
place_links         place_id, title, url, link_type

expenses            trip_id, schedule_id?, place_id?, title,
                    total_amount, currency, fx_rate, amount_base,
                    paid_by, split_type(equal|item),
                    payer_type(shared|individual), usage_type, pay_method(cash|card),
                    is_deposit, settlement_status, expense_date, memo, receipt_id?
expense_participants expense_id, user_id, amount, is_settled  ← 정산 단일 소스
expense_items       expense_id, name, amount, quantity
expense_item_members expense_item_id, user_id
receipts            trip_id, expense_id?, image_url, ocr_text,
                    parsed_store_name, parsed_date, parsed_total_amount

shopping_items      trip_id, name, category, target_price, actual_price,
                    currency, memo, is_purchased, created_by  (개인별 RLS)

photos              trip_id, place_id?, schedule_id?, uploaded_by,
                    thumbnail_url, compressed_url, original_url?,
                    original_expires_at, taken_at, file_size, width, height

push_subscriptions  user_id, endpoint, keys(p256dh,auth)  (VAPID)
notifications       trip_id?, user_id, type, title, body, url?,
                    dedupe_key, is_read  · UNIQUE(user_id,dedupe_key)
```

**FK 규칙**: 여행 하위 데이터는 `ON DELETE CASCADE`, 선택 연결(place_id/schedule_id/receipt_id)은 `SET NULL`.

---

## 7. 시스템 아키텍처

```
[클라이언트]
 PWA: Next.js 16 (App Router, RSC + 서버액션), TypeScript, Vanilla CSS
 상태/캐시: TanStack Query (탭 캐싱)
 지도: Leaflet · 사진: exifr/heic2any (브라우저 압축)
        │ supabase-js (SSR client + signed URL)
        ▼
[Supabase]
 Auth(Google/Magic Link) · PostgreSQL + RLS · Storage(trip-assets, signed URL)
 Edge Functions(Deno):
   accept-invite     초대 토큰 검증·합류(원자적)
   ocr-receipt       Google Vision 프록시 OCR
   send-push         VAPID 웹 푸시 발송
   cleanup-originals 3일 경과 원본 사진 정리(스케줄)
   google-places     장소 검색/사진 프록시
        │
        ▼
[외부] Google Vision OCR · Google Places · Open-Meteo(날씨) · 환율 API · Google Maps(외부 경로 링크) · OSM 타일

[배포] Vercel (Tokyo 리전 — 지연 최소화)
```

**보안 원칙**
- 외부 API 키는 전부 Edge Function 뒤에 은닉(클라이언트 노출 금지)
- 모든 테이블 RLS, Storage 경로(`trips/{tripId}/...`) 기반 접근 제어
- 민감 쓰기(초대 합류, 알림 생성)는 service-role/Edge에서만

---

## 8. 비기능 요구사항

| 항목 | 요구 |
|------|------|
| 성능 | 탭 전환 캐시 적중 < 300ms · 워크스페이스 초기 로드에서 사진 분리 lazy load |
| 비용 | 사진은 thumbnail/compressed만 표시(원본 egress 0), 원본 3일 후 정리, OCR 1회 캐시 |
| 가용성 | Vercel + Supabase 관리형. 오프라인 조회 지원, 쓰기는 온라인 |
| 보안 | RLS 전면 적용, 키 서버 은닉, 초대 토큰 만료/한도/무효화 |
| 접근성/모바일 | 모바일 우선, 하단 탭, 터치 타깃·깜빡임 최소화 |
| i18n | 통화·환율 다국가, UI는 한국어 우선 |

---

## 9. Flutter 네이티브 전환 (로드맵)

> 상세: `plan/flutter-migration.md`. **백엔드(Supabase)는 100% 재사용**, UI+상태관리만 재작성.

**전환 정당성(게이트)**: ① PMF 검증 ② iOS 웹푸시 불안정이 진짜 페인 ③ 2~3개월 기능 정지 감당 — 모두 YES일 때 착수.

| Phase | 내용 | 기간 |
|------|------|------|
| 0 | 셋업(Flutter, supabase_flutter, Riverpod, go_router, freezed, 디자인 토큰) | 1주 |
| 1 | Auth(OAuth 딥링크 — 리스크 최우선) + 여행 목록 | 1~2주 |
| 2 | 핵심 화면(대시보드/일정/경비·정산/장소·투표·쇼핑) | 3~4주 |
| 3 | 부가(사진·지도·마이페이지·알림센터) | 2~3주 |
| 4 | **푸시 FCM 전환**(firebase_messaging, send-push 교체, 토큰 테이블) | 1주 |
| 5 | 출시(스토어 등록·심사·베타) | 1~2주 |

- 권장: **전면 재작성**(WebView 래퍼는 Apple 4.2 리젝 위험으로 비권장)
- 전환 완료까지 **PWA 병행 운영**(사용자 이탈 방지)
- 주요 변환: 서버액션 → repository 메서드, Leaflet → flutter_map, 브라우저 압축 → flutter_image_compress, 웹푸시 → FCM

---

## 10. 미해결 이슈 & 결정 필요

| # | 이슈 | 비고 |
|---|------|------|
| 1 | Flutter 전환 착수 여부 | 게이트 통과 판단 필요 |
| 2 | Kakao 로그인 우선순위 | 한국 사용자 비중 고려 |
| 3 | 공금/총무 권한의 명시적 역할화 여부 | 현재는 관례적 운용 |
| 4 | 환율 자동 갱신 주기·소스 신뢰도 | 정산 정합성 직결 |
| 5 | 알림 트리거 정책 세분화(과다 알림 방지) | dedupe 외 빈도 제한 |
| 6 | 사진 여행별 용량 상한 정책 | 비용 상한 정의 |

---

## 부록 A. v1 기획서 대비 변경 요약

| 영역 | v1 | v2(현재) |
|------|-----|----------|
| 정산 | N빵 / 항목별 2종 | + **공금/개인·회비 충전·결제수단·정산상태** 다차원 모델 |
| 장소 | 등록·조회 | + **위시리스트 + 좋아요/별로 투표**, Google Places 검색 |
| 일정 | 시간 선택·정렬 | + **확정/위시 상태 + 일정 투표** |
| 쇼핑 | 없음 | **개인 쇼핑 리스트** 추가 |
| 알림 | 없음 | **인앱 알림 센터 + 웹 푸시(VAPID)** |
| 대시보드 | 없음 | **날씨(내일)·환율 카드** |
| 성능 | — | **Vercel Tokyo + TanStack Query 캐싱 + 사진 lazy API** |
| 플랫폼 | PWA | + **Flutter 네이티브 전환 계획** |
```

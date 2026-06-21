# moyeo — Flutter 마이그레이션 / 네이티브 출시 Plan

> 작성: 2026-06-08. CCG advisor(Codex/Gemini) CLI가 설정 에러로 실패하여 Claude 직접 종합.

## 0. 결론 (TL;DR)

1. **백엔드(Supabase)는 100% 재사용** — 마이그레이션 = 프론트엔드만 재작성. 이게 가장 큰 무기.
2. **전면 Flutter 재작성을 권장**. WebView 래퍼는 앱스토어 심사 리스크 + 기술부채라 비추.
3. 단, **"지금 네이티브가 정말 필요한가" 게이트를 먼저 통과**할 것. 진짜 페인이 iOS 웹푸시 불안정이라면, 그 동기가 충분히 강함.
4. 1인 풀타임 기준 **약 2~3개월**.

---

## 1. PWA vs 네이티브 — 현실 점검

### 네이티브가 진짜 이기는 지점
- **iOS 푸시 안정성** ★ 가장 강한 명분. iOS 웹푸시는 "홈 화면 추가" 필수 + 불안정(이번 세션에서 계속 씨름한 부분). 네이티브 FCM/APNs는 안정적.
- 카메라/사진 접근, 햅틱, 백그라운드 — 매끄러움
- 앱스토어 신뢰도/노출 (단, 무명 신규앱은 검색 유입 미미)

### PWA로 충분한 지점
- 한국은 **카톡 링크 공유** 문화 → PWA 링크 전파가 오히려 마찰 적음(설치 불필요)
- 일정/경비/지도/사진 등 기능 자체는 PWA로 다 됨

### 냉정한 판단
- "앱이 보급에 유리"는 **부분적으로만 사실**. 앱스토어 검색 유입보다 카톡 바이럴이 핵심 채널이면 PWA가 전파에 더 유리할 수도.
- 전환의 **진짜 정당한 동기 = iOS 푸시 + 앱 신뢰감**. 이게 확실하면 진행, 아니면 보류 후 PWA 개선.

---

## 2. 백엔드 재사용 (변경 거의 0)

| 영역 | 현재 | Flutter |
|------|------|---------|
| Auth | supabase-js OAuth | `supabase_flutter` (동일 프로젝트) |
| DB/RLS | supabase-js | Dart SDK — API 거의 동일 |
| Storage | signed URL | Dart SDK 동일 |
| Realtime | (미사용/일부) | Dart SDK 동일 |
| Edge Functions | accept-invite, ocr-receipt, send-push, cleanup-originals | `functions.invoke()` 그대로 |
| 24개 마이그레이션 / RLS | — | **그대로 유지** |

→ DB·RLS·Edge Function·Storage 정책 전부 재사용. **재작성 대상은 UI + 상태관리뿐.**

---

## 3. 마이그레이션 난이도 맵

### 🟢 쉬움 (기계적 변환)
- 데이터 모델: TS `type` → Dart `class`/`freezed`
- Supabase 쿼리: JS 체이닝 → Dart 체이닝 (거의 1:1)
- 화면 레이아웃: inline style → Flutter 위젯 (양은 많지만 단순)

### 🟡 중간
- **상태관리**: RSC + 서버액션 패턴이 사라짐 → 전부 클라이언트 fetch + **Riverpod** (추천). 서버액션 → repository 메서드로 전환
- **라우팅**: Next 파일 라우팅 → `go_router`
- **지도**: Leaflet → `flutter_map` (동일 OSM 타일, 거의 직역)
- **사진 압축**: 브라우저 canvas → `image` / `flutter_image_compress`

### 🔴 까다로움
- **OAuth (Kakao/Google)**: 웹 리다이렉트 → 네이티브 딥링크
  - Google: `supabase.auth.signInWithOAuth` + 앱 deep link scheme (`io.moyeo://login-callback`)
  - Kakao: `kakao_flutter_sdk`로 네이티브 로그인 후 Supabase 세션 연결, 또는 Supabase OAuth 딥링크
  - iOS Universal Links / Android App Links 설정 필요
- **웹푸시 → FCM**: 가장 손이 가는 부분
  - `firebase_messaging` 도입, FCM 토큰을 `push_subscriptions` 대체 테이블에 저장
  - `send-push` Edge Function을 web-push(VAPID) → FCM HTTP v1 API로 교체
  - APNs 인증서/키 설정
- **영수증 OCR**: `ocr-receipt` Edge Function 그대로 호출 — **변경 없음** ✅

---

## 4. 선택지 비교

| 옵션 | 기간(1인) | 장점 | 단점 |
|------|----------|------|------|
| **A. 전면 Flutter 재작성** | 2~3개월 | 깔끔, 진짜 네이티브 UX, 기술부채 없음 | 그동안 기능개발 정지 |
| **B. Flutter WebView 래퍼** | 1~2주 | 빠른 출시 | **Apple 4.2 가이드라인 리젝 위험**(단순 웹래퍼), 푸시 브릿지 필요, 기술부채 |
| **C. 하이브리드 점진** | — | WebView 출시 후 화면별 네이티브화 | 두 코드베이스 동시 유지 부담 |

**추천: A (전면)**. B는 심사 리스크가 실재(여행앱+단순 래퍼는 리젝 사례 많음)하고, 결국 네이티브로 가야 해서 두 번 일.

---

## 5. 의사결정 게이트 (착수 전 자문)

1. **유저/PMF 검증됐나?** 아직 초기면 전면 재작성은 리스크. PWA로 검증 먼저.
2. **전환의 진짜 동기가 iOS 푸시인가?** 그렇다면 강한 정당성.
3. **2~3개월 기능 정지를 감당 가능한가?**
4. 셋 다 YES → 전면 Flutter. 하나라도 애매 → PWA 유지 + 푸시 개선 우선.

---

## 6. 전면 Flutter 로드맵 (착수 시)

- **Phase 0 — 셋업 (1주)**: Flutter 프로젝트, `supabase_flutter`, Riverpod, go_router, freezed, 디자인 토큰(현재 globals.css 변수 → ThemeData)
- **Phase 1 — Auth + 여행목록 (1~2주)**: OAuth 딥링크(가장 먼저, 리스크 큰 것부터), 세션 유지, 여행 CRUD
- **Phase 2 — 핵심 화면 (3~4주)**: 대시보드(날씨/환율), 일정(드래그·날짜이동·편집모드), 경비/정산(환율·N분의1), 장소(투표·쇼핑)
- **Phase 3 — 부가 (2~3주)**: 사진(업로드/압축), 지도(flutter_map), 마이페이지, 알림센터
- **Phase 4 — 푸시 FCM 전환 (1주)**: firebase_messaging, send-push Edge Function 교체, 토큰 테이블
- **Phase 5 — 출시 (1~2주)**: 스토어 등록, 스크린샷/심사 대응, 베타(TestFlight/내부테스트)

→ 합계 **약 10~13주**.

### 권장 순서 원칙
- **리스크 큰 것 먼저** (OAuth 딥링크, 푸시) — 막히면 일정 전체에 영향
- 화면은 데이터 의존도 낮은 것부터(여행목록 → 대시보드 → 탭들)
- PWA는 전환 완료까지 **그대로 운영** (병행, 사용자 이탈 방지)

---

## 7. 리스크 & 완화

| 리스크 | 완화 |
|--------|------|
| Kakao OAuth 네이티브 연동 난이도 | Phase 1에서 최우선 검증, 안 되면 Google 우선 출시 |
| FCM 전환 시 send-push 회귀 | Edge Function 버전 분기(web-push/FCM 공존 기간) |
| 2~3개월 기능정지 | PWA 병행 운영, 신규기능은 전환 후 |
| 1인 번아웃 | Phase별 출시 가능 단위로 끊어 동기 유지 |
| 앱스토어 심사 지연 | Phase 4 끝나면 즉시 베타 제출, 심사와 잔여작업 병렬 |

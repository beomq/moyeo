# 모여행 (moyeo)

**모여행(moyeo)**은 동행들과 함께 실시간으로 일정, 장소, 경비, 사진을 기록하고 정산하는 PWA(프로그레시브 웹 앱) 기반 여행 플래너 서비스입니다.

## 주요 기능
* **👥 실시간 동행 초대 및 공유**: 초대 링크를 통해 친구들을 여행 계획에 합류시킵니다.
* **📅 직관적인 일정 및 장소 관리**: 여행 날짜별 장소를 Google Maps 연동과 순서 변경으로 손쉽게 구성합니다.
* **💰 똑똑한 공금 및 개인 경비 정산**:
  * 공금 예산 회비 충전 관리.
  * 총무만 공금을 등록하고, 일반 멤버는 개인돈(현금/카드)만 기록하도록 권한 제어.
  * 일정 연동 시 결제 장소 및 날짜 자동 Pre-fill.
  * 수동 기입이 필요 없는 실시간 자동 환율 연동 및 백그라운드 환산.
* **🌦️ 실시간 날씨 및 단일 환율 노출**: 대시보드에서 여행지의 실시간 날씨와 현재 국가의 환율을 1초 만에 확인합니다.
* **🖼️ 추억 사진 업로드**: Storage 연동을 통해 현지에서 찍은 고품질의 사진을 함께 소장합니다.

## 기술 스택
* **Frontend**: Next.js 16 (App Router), TypeScript, Vanilla CSS
* **Database / Auth**: Supabase (PostgreSQL)
* **Storage**: Supabase Storage
* **Mobile**: Flutter (fvm 핀 고정)
* **Deployment / Runtime**: Bun / Next Server (Vercel)

## 저장소 구조 (모노레포)

```
trip/
├── apps/
│   ├── web/        # Next.js 웹 (trip-compass) — Vercel 배포
│   └── mobile/     # Flutter 앱 (moyeo)
├── supabase/       # 백엔드: Edge Functions, DB 마이그레이션, 스키마
├── docs/           # 기획서·PRD·디자인 시안(HTML)·계획 문서
└── AGENTS.md       # 에이전트 작업 지침
```

## 개발

```bash
# 웹
cd apps/web && bun install && bun run dev

# 모바일
cd apps/mobile
fvm flutter pub get
fvm dart scripts/dev/materialize_client_config.dart \
  --source ../web/.env.local \
  --output .omo/client-config.local.json
fvm flutter run \
  --dart-define-from-file=.omo/client-config.local.json
```

백엔드는 `supabase/` (Edge Functions·마이그레이션)에 있습니다. Supabase DB 부트스트랩의 유일한 소스는 `supabase/migrations/`입니다.

## 배포 (Vercel) — 중요

모노레포 전환으로 웹이 `apps/web` 하위로 이동했습니다. Vercel 프로젝트(`moyeo`)의
**Settings → Build & Development → Root Directory** 를 `apps/web` 로 변경해야 빌드가 정상 동작합니다.

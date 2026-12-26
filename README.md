# 모여행 (moyeo)

**모여행(moyeo)**은 동행들과 일정, 장소, 경비, 사진을 공유하고 정산하는 모바일 여행 플래너입니다.

## 구성

- **모바일 앱**: Flutter (`apps/mobile`)
- **백엔드**: Supabase PostgreSQL, Auth, Storage, Edge Functions (`supabase`)
- **초대 링크**: 앱 열기와 스토어 안내만 담당하는 정적 사이트 (`apps/links`)

초대 사이트의 운영 주소는 <https://moyeo-invite.pages.dev>이며 Cloudflare Pages 프로젝트 `moyeo-invite`는 `apps/links`를 배포 루트로 사용합니다. 배포된 association 응답과 Apple/Google 검증 서비스 확인 후 공유 링크는 이 HTTPS 주소를 사용합니다. 실제 서명 빌드의 물리 기기 링크 디스패치는 별도 릴리스 점검 항목입니다.

Next.js 웹 애플리케이션은 운영하지 않습니다. 제품 기능은 Flutter 앱에서 제공하고, 초대 사이트에는 제품 UI나 서버 로직을 두지 않습니다.

## 저장소 구조

```text
trip/
├── apps/
│   ├── mobile/    # Flutter 앱
│   └── links/     # 작은 정적 초대 랜딩
├── supabase/      # Edge Functions, DB 마이그레이션, 스키마, 백엔드 테스트
├── tests/         # 저장소 수준 회귀 테스트
└── docs/          # 기획서, 이전 설계 기록, 디자인 자료
```

## 개발

```sh
# 저장소 수준 백엔드 테스트/도구 의존성
bun install
bun run test

# 모바일
cd apps/mobile
fvm flutter pub get
fvm flutter run
```

Supabase DB 부트스트랩의 유일한 소스는 `supabase/migrations/`입니다. 로컬 백엔드 실행과 배포에는 Supabase CLI를 사용합니다. 모바일 배포, Supabase 배포, 정적 초대 사이트 배포는 서로 독립적이며 이 저장소의 명령은 원격 서비스 설정을 변경하지 않습니다.

모바일 앱은 `v버전` 태그에서 배포 작업을 실행해 배포합니다. 절차와 필요한 비밀키는 [앱 배포](apps/mobile/docs/release/app-release.md)에 있습니다.

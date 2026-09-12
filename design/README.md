# Moyeo (모여) 소스코드 기반 통합 디자인 시스템 마스터 시트 (`.pen` v2.17)

본 디자인 시스템은 이미지 스크린샷 기반의 어림짐작이 아닌, **Flutter 모바일 앱 소스코드(`apps/mobile/lib/`)의 토큰 클래스와 위젯 AST를 100% 역설계(Reverse-Engineering)하여 구축한 양방향(Bidirectional) 디자인 시스템**입니다.

Pen.app(`pen.dev`)에서 변경한 디자인 토큰은 자동화 스크립트를 통해 Flutter 코드베이스로 즉시 동기화되며, Flutter 소스코드의 변경 사항 역시 `.pen` 파일로 즉시 역반영됩니다.

---

## 📌 파일 위치

- **메인 디자인 시스템:** [`design/moyeo_design_system.pen`](file:///Users/beomseok/Desktop/프로젝트/trip/design/moyeo_design_system.pen) (Git 버전 관리 대상)
- **문서화 백업:** [`docs/design/moyeo_design_system.pen`](file:///Users/beomseok/Desktop/프로젝트/trip/docs/design/moyeo_design_system.pen)
- **토큰 양방향 동기화 CLI:** [`design/sync_tokens.py`](file:///Users/beomseok/Desktop/프로젝트/trip/design/sync_tokens.py)

---

## 🔄 코드-디자인 양방향 동기화 (Bidirectional Sync)

디자인 파일(`.pen`)과 Flutter 소스코드(`app_theme.dart`, `app_spacing.dart`) 간의 일치 여부를 검사하고 자동 동기화할 수 있습니다:

```bash
# 1. 디자인 토큰 일치 상태 검사 (22개 색상 + 11개 간격 토큰 100% 검증)
python3 design/sync_tokens.py check

# 2. pen.dev에서 수정한 토큰을 Flutter 소스코드로 자동 반영
python3 design/sync_tokens.py pen2code
```

---

## 캔버스 6대 보드 구성 (소스코드 AST 1:1 대응)

```
[ Canvas (Infinite 2D Workspace) ]
│
├── 01_Foundations_Board (x: 0, w: 940) · app_theme.dart & app_spacing.dart
│   ├── AppColors: primary (#4F46E5), hover (#4338CA), light (#EEF2F6), secondary (#10B981)
│   ├── AppColors (Neutrals): background (#F9FAFB), surface (#FFFFFF), textPrimary (#111827), textSecondary (#6B7280), border (#E5E7EB)
│   ├── Semantics: danger (#EF4444), warning (#F59E0B), info (#3B82F6), success (#10B981)
│   ├── AppSpacing (4px Grid): s2, s4, s6, s8, s10, s12, s14, s16, s20, s24, s32
│   ├── AppDecorations (Radii): radiusSmall (8), radiusMedium (12), radiusLarge (16), radiusDialog (20), radiusSheet (24), pill (9999)
│   └── AppBorders & Shadows: thin (1px), regular (1.5px), thick (2px), AppCard double shadow
│
├── 02_Brand_Board (x: 980, w: 760) · app_logo.dart & custom_button.dart
│   ├── Official AppLogo: 가로형 워드마크 (종횡비 2.9, 높이 88) 및 48x48 심볼 마크
│   ├── Welcome Onboarding Banner ("함께 떠나는 설렘, 모여에서 완벽하게 기록하세요")
│   └── Certified Social Auth Buttons:
│       ├── Kakao (컨테이너 #FEE500, 심볼 #191919, 반경 12)
│       ├── Google (컨테이너 #FFFFFF, 보더 #747775, 심볼 #1F1F1F, 반경 12)
│       └── Apple (컨테이너 #000000, 텍스트 #FFFFFF, 반경 12)
│
├── 03_Typography_Board (x: 1780, w: 900) · app_theme.dart (AppTextStyles)
│   ├── displayLarge (32px, w700, 1.3) / displayMedium (28px, w700, 1.3)
│   ├── titleLarge (24px, w700, 1.3) / headlineLarge (22px, w700, 1.3) / titleMedium (18px, w700, 1.35)
│   ├── bodyLarge (16px, w400, 1.5) / bodyMedium (15px, w400, 1.5) / bodySmall (14px, w400, 1.45)
│   └── caption (12px, w500, 1.4) / labelSmall (11px, w500, 1.4)
│
├── 04_Controls_Board (x: 2720, w: 920) · app_chip.dart, app_icon_button.dart
│   ├── AppChip: Neutral (Unselected/Selected), Primary, Destructive, Compact 모드
│   ├── AppIconButton: 44x44 터치 타깃, 원형 보더, Neutral/Primary/Destructive
│   ├── AppAvatar & AppAvatarStack: 반경 13/20/22/26, 12px 오버랩 스택
│   ├── Trip Badges: LIVE NOW (#F97316), D-Day (#2563EB), 정산 완료 (#10B981), 정산 전 (#F59E0B)
│   └── System Travel Icons: 16개 핵심 여행/내비게이션 벡터 아이콘
│
├── 05_Components_Board (x: 3680, w: 1200, reusable: true)
│   ├── CustomButton: Large (52h), Medium (44h), Small (44h), Outlined, Destructive
│   ├── AppCard: 20px 패딩, 16px 반경, 은은한 이중 그림자
│   ├── WorkspaceTabBar: 48h 높이, 5개 탭(홈/일정/경비/사진/위시리스트), 2px 인디케이터
│   ├── Navigation/RootBottomNav: 여행(active) / 마이페이지(inactive)
│   ├── Component/MainTripCard: 220px 커버 + D-Day + 타이틀 + 멤버 아바타 스택 + 화살표
│   ├── Component/NewJournalCard: 44x44 아이콘 박스 + 제목/부제 + 32x32 플러스 원형 버튼
│   ├── Component/SubTripCard: 60x60 썸네일 + 여행명 + 일정 + D-Day 뱃지
│   ├── Component/DashboardWeatherCard: 146h 높이, 20px 반경, 도시 뱃지 + 구름 아이콘 + 기온/날씨요약 + 산책 코멘트 + 내일 예보
│   ├── Component/DashboardFxCalculatorCard: 146h 높이, 20px 반경, 환율 뱃지 + 계산기 아이콘 + 실시간 환율 텍스트 + 기준통화 안내
│   ├── Component/ScheduleTimelineCard: 80x80 사진 + 시간/카테고리 + 일정명 + 삭제 원형 버튼
│   ├── Component/ScheduleDateSelector: 가고싶은곳 하트 탭 + 일차별 요일/날짜 셀렉터
│   └── Component/ExpensesSettlementCard: 블루 그라데이션, 24px 반경, 실시간 잔액 정산 CTA
│
└── 06_Screen_Prototypes_Board (x: 4940, w: 2260) · 19개 전체 실화면 (5대 플로우 행 구조)
    ├── [Flow 01 · Auth & Invites (인증 & 초대)]
    │   ├── Screen 01: 01_LoginScreen (공식 AppLogo 96 + 카카오/구글/애플 소셜 로그인 3종)
    │   ├── Screen 02: 02_InviteAcceptanceScreen (초대장 수락: 여행 카드 + 동행자 안내 + 참여 CTA)
    │   └── Screen 03: 03_TripInviteDialog (초대 코드/링크 입력 모달 + 자동 붙여넣기 가이드)
    ├── [Flow 02 · Main & Account (메인 & 계정)]
    │   ├── Screen 04: 04_AllTrips (나의 여행 목록: 라이브 카드 + 저널 작성 + 예정 여행 + 바텀 내비)
    │   ├── Screen 05: 05_AddTripDialog (새 여행 등록 모달: 국가/도시 드롭다운 + 날짜 범위 + 통화)
    │   ├── Screen 06: 06_Profile (마이페이지: 프로필 카드 + 누적 경비 + 카테고리별 통계 + 계정 설정)
    │   └── Screen 07: 07_NotificationScreen (알림 센터: 정산/위시리스트/초대/환율 실시간 알림 카드)
    ├── [Flow 03 · Workspace 5 Tabs (워크스페이스 5대 탭)]
    │   ├── Screen 08: 08_TripDashboard (홈 탭: 220px 커버 + 탭바 + 2열 날씨/환율 카드(146h, 20px 반경) + 여행 멤버 패널(총무/메이트 뱃지, 초대) + 공금 예산 현황 카드(총무설정, 회비미입금) + 오늘의 일정 리스트 카드(비행기 아이콘, 일정 비움 상태))
    │   ├── Screen 09: 09_TripSchedule (일정 탭: 시간별 타임라인 헤더 + 순서 변경 + 가고싶은곳/날짜 셀렉터 + 수직 트랙 타임라인 + 80x80 사진/카테고리/삭제버튼 카드 + 차 이동거리 + FAB)
    │   ├── Screen 10: 10_TripExpenses (경비 탭: 블루 그라데이션 정산 카드 + 1/N 지출 내역 + 필터 칩)
    │   ├── Screen 11: 11_TripPhotos (사진 탭: 날짜 필터 칩 + 3열 반응형 사진 그리드 + 업로더 뱃지)
    │   └── Screen 12: 12_TripWishlist (위시리스트 탭: 카테고리 칩 + 좋아요/싫어요 투표 + 투표자 아바타 스택)
    ├── [Flow 04 · Detail Screens (상세 조회 & 권한)]
    │   ├── Screen 13: 13_ScheduleDetailScreen (일정 상세: 240px 히어로 + 상단 액션/카메라 + 확정일정/포털검색 카드 + 연동장소/구글지도 + 유튜브링크 + 연동경비 + 사진 3장 + 50px 경비추가 바텀바)
    │   ├── Screen 14: 14_ExpenseDetailScreen (경비 상세: 1/N 분할 내역 + 멤버별 수납 확인 + 영수증 사진)
    │   └── Screen 15: 15_MemberPermissionsScreen (권한 관리: 권한 안내 가이드 + 멤버별 역할 드롭다운)
    └── [Flow 05 · Modals & Bottom Sheets (등록 모달 & 바텀시트)]
        ├── Screen 16: 16_AddScheduleDialog (일정 추가 모달: 구글 장소 검색 + 카테고리 + 오전/오후 시간 + 메모)
        ├── Screen 17: 17_AddExpenseScreen (지출 기록 화면: 금액/통화 + 실시간 환율 + 결제자/정산대상 + 영수증 OCR)
        ├── Screen 18: 18_WeatherDetailSheet (날씨 상세 바텀시트: 핸들 + 7일 주간 일별 예보 + 강수확률)
        └── Screen 19: 19_TreasurerSettingsSheet (총무 설정 바텀시트: 핸들 + 멤버 라디오 리스트 + 총무 지정 CTA)
```

---

## 💡 화면 구조 설계 원칙 (실제 앱 구조 100% 반영)

1. **내비게이션 구조의 명확한 분리**:
   - **홈/목록 화면(`01_AllTrips`)**: 루트 화면으로 하단에 2탭 바텀 내비게이션(`여행`, `마이페이지`)이 배치됩니다.
   - **여행 워크스페이스 화면(`02` ~ `05`)**: 바텀 내비게이션이 존재하지 않으며, 상단 220px 히어로 커버 바로 아래(**"중간보다 좀 위"**)에 고정된 `WorkspaceTabBar`(`홈`, `일정`, `경비`, `사진`, `위시리스트`)를 통해 탭을 전환합니다.
2. **간격과 패딩의 단일 출처(Single Source of Truth)**:
   - 카드 패딩: `AppSpacing.all20` (20px), 카드 간격: `AppSpacing.s12` / `s16`
   - 모서리 반경: `AppDecorations.radiusMedium` (12px), `radiusLarge` (16px), `radiusXLarge` (24px)
   - 보더 두께: `AppBorders.widthThin` (1px), `widthThick` (2px)
3. **한글 텍스트 렌더링 및 폰트 100% 로컬 임베딩 (`SUIT` + `fonts: []`)**:
   - Pen.app의 CanvasKit/Skia 그래픽 엔진은 원격 폰트(Google Fonts) 지정 시 10MB 이상의 글리프 파일을 비동기 네트워크 다운로드(`window.fetch`)합니다. 네트워크 지연이나 다운로드 실패 시 영문 전용 폴백(`Noto Sans`)으로 떨어져 **한글이 공백/두부(tofu)로 깨지는 치명적인 원인**이 있었습니다.
   - 또한, 실제 모바일 앱의 메인 폰트는 `Noto Sans KR`이 아닌 **`SUIT`**(`fontFamily: 'SUIT'`, `apps/mobile/lib/core/theme/app_theme.dart`)입니다.
   - Pen.app 공식 스키마의 루트 **`fonts: [...]`** 속성을 활성화하고, 실제 프로젝트 폰트 에셋(`apps/mobile/assets/fonts/SUIT-*.ttf`)을 `design/assets/fonts/`로 직접 복사하여 로컬 경로(`url: "./assets/fonts/SUIT-Regular.ttf"`)로 지정했습니다.
   - 이로써 Pen.app이 Electron IPC `read-file`을 통해 디스크에서 1ms 만에 로컬 폰트를 즉시 로드하므로, **네트워크 지연 없이 한글이 완벽하고 선명하게 100% 렌더링**됩니다. (보조 폰트로 `Pretendard`, `Noto Sans KR`도 함께 번들링)

4. **실제 프로젝트 브랜드 및 소셜 로그인 에셋 100% 반영**:
   - 플레이스홀더나 임의의 벡터 대신, 실제 프로젝트 저장소의 공식 에셋을 `design/assets/brand/`로 연동하여 Pen.app 사양(`{ type: "image", url: "./assets/brand/...", mode: "fit" }`)으로 직접 임베딩했습니다:
     - **공식 워드마크 (`AppLogo`)**: `apps/mobile/assets/brand/moyeo_wordmark.png` (가로 280, 세로 96 / 185×64 / 139×48)
     - **공식 앱 아이콘**: `apps/mobile/AppIcons/Assets.xcassets/AppIcon.appiconset/1024.png` (96×96 / 64×64 / 48×48)
     - **공식 3x 소셜 로그인 마크**:
       - **카카오**: `kakao_mark.png` (컨테이너 `#FEE500`, 텍스트 `카카오로 계속하기` `#191919`, 반경 12, 높이 52)
       - **구글**: `google_mark.png` (컨테이너 `#FFFFFF`, 보더 `#747775`, 텍스트 `Google로 계속하기` `#1F1F1F`, 반경 12, 높이 52)
       - **애플**: `apple_mark.png` (컨테이너 `#000000`, 텍스트 `Apple로 계속하기` `#FFFFFF`, 반경 12, 높이 52)
     - **로그인 화면 (`Screen_01_LoginScreen`)**: 실제 앱 화면 스크린샷(`00-login-light.png`) 및 코드(`login_screen.dart`)를 1:1로 반영하여 가공의 이용약관 문구를 제거하고 상단 로고, 중앙 여백, 하단 3대 소셜 버튼 배치를 완벽하게 일치시켰습니다.
5. **일정 탭(`09_TripSchedule`) 및 일정 상세(`13_ScheduleDetailScreen`) 정밀 역설계**:
   - **일정 탭 (`09_TripSchedule`)**:
     - 상단 헤더: `시간별 타임라인` (18px bold) + 우측 `순서 변경` (primaryLight 캡슐 버튼)
     - 일차 선택기 (`ScheduleDateSelector`): 외곽 카드 컨테이너(16px 반경) 내 좌측 `❤️ 가고 싶은 곳` 칩 + `목 10`(선택 primary 활성화), `금 11`, `토 12`, `일 13` 요일/일자 칩
     - 수직 타임라인: 좌측 36px 수직 라인 트랙과 12x12 노드 서클(`○`), 우측 80x80 사진 썸네일(`thumb_tsukiji.png`, `thumb_sensoji.png`, `thumb_shibuya.png`) + 시간/카테고리 뱃지 + 제목 + 우측 원형 삭제 버튼
     - 이동 거리 안내: 노드와 카드 사이에 `🚗 차로 8분 이동 (6.0km)`, `🚗 차로 14분 이동 (10.6km)` 타임라인 연동
     - FAB: 우측 하단 52x52 원형 플로팅 액션 버튼(+)
   - **일정 상세 (`13_ScheduleDetailScreen`)**:
     - 상단 슬리버 헤더 (`DetailSliverHeader`): 240px 센소지 사진 커버 + 좌측 뒤로가기(`chevron-left`) + 우측 수정/삭제 2버튼 + 하단 우측 플로팅 대표 이미지 변경 카메라 버튼(`📷`)
     - 일정 정보 카드 (`DetailScheduleInfoCard`): 상단 `확정 일정` 캡슐 뱃지 + 일자 + 일정 타이틀(22px bold) + 시간 + 메모 + `유튜브 검색` / `네이버 검색` 2대 포털 원클릭 추천 버튼
     - 연동 장소 카드 (`_buildAssociatedPlaceCard`): 46x46 카테고리 아이콘 + 장소명 + 주소 + 구글 평점(4.6★) 및 리뷰 수 + `구글 지도 열기 ↗`
     - 공유 링크 카드 (`_buildShareLinksCard`): `🔗 관련 공유 링크` + 유튜브/블로그 연동 링크
     - 연동 경비 카드 (`_buildAssociatedExpensesCard`): 결제자 및 1/N 환산 금액
     - 일정 사진 카드 (`PhotoUploadSection`): 3열 정방형 업로드 사진 그리드
     - 바텀 액션바 (`DetailBottomActionBar`): 하단 고정 50px 풀너비 `연동 경비 추가 💰` 버튼

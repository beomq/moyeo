# 버튼·카드·모달 스타일 시스템 설계

> UI_UX_IMPROVEMENTS.md 기반. 범위: 토대 + 주요 화면 적용. primary는 인디고(#4F46E5) 유지.

## 1. 테마 토대 — `lib/core/theme/app_component_themes.dart` (신규)

- **ColorScheme.fromSeed** (라이트/다크): 인디고 시드 + surface/onSurface/error/outline을 기존 토큰으로 오버라이드 → M3 기본 보라 누수 차단
- **버튼 테마**: Elevated/Filled/Outlined/Text 공통 radius 12, w600 15px, elevation 0, 최소 높이 44(터치 타깃), disabled 색 명시
- **cardTheme**: surface, elevation 0, surfaceTint 제거, radius 16
- **dialogTheme**: surface, radius 20, 타이틀 18 w700 / 본문 15 (M3 기본 28 충돌 해소 — AlertDialog 12곳 자동 통일)
- **snackBarTheme**: floating, radius 12, 라이트 `#111827` / 다크 `#25252D` 배경
- **bottomSheetTheme**: surface, 상단 radius 24, dragHandle 색, surfaceTint 제거
- **FAB 테마**: primary 배경, radius 16 통일
- **dividerTheme**: border 토큰

`app_theme.dart`의 lightTheme/darkTheme에 연결. 런타임 themed 색상은 `context.colors` 경로로 통일한다.

## 2. 공통 위젯

- **AppCard** (신규, common_widgets): radius 16, 라이트 = 이중 그림자(alpha 0.06+0.04), 다크 = elevated surface `#1C1C21` + 보더 `#2A2A38`, onTap 시 InkWell ripple 내장
- **CustomButton 확장**: 사이즈 variant(large 52 / medium 44 / small 36), `isLoading`, `enabled`, 기존 4종 생성자 호환 유지, `context.colors` 사용으로 전환

## 3. 적용 (주요 화면)

- `TripCard` → AppCard 기반 재작성
- main.dart 홈 화면의 버튼·카드 새 스타일 적용
- 바텀시트 radius 22/24 혼재 → 24 통일, surface 배경형은 shape/배경 지정 제거(테마 위임)
- AlertDialog·SnackBar는 테마로 자동 통일

## 검증

`fvm flutter analyze` 통과 + 시뮬레이터 라이트/다크 확인.

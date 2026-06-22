# 스타일 토큰 치환 가이드

UI/로직 분리 리팩토링 중 **하드코딩 스타일 → 디자인 토큰** 치환 작업의 컨벤션.
`trip_list/` 파일럿(2026-06-22)에서 확정한 규칙. 다른 feature 적용 시 이 문서를 기준으로 한다.

> 목표: "보더/색/간격을 한 곳에 정의하고 가져다 쓰기" → 한 곳만 바꾸면 전체 반영.

---

## 토큰 자산 (어디서 가져오나)

| 토큰 | 파일 | 용도 |
|---|---|---|
| `AppColors.*` | `core/theme/app_theme.dart` | 정적 색상 상수 (ThemeColor = 다크/라이트 동시) |
| `colors.*` (`AppColors.of(context)`) | 〃 | context 기반 동적 색상 (선호) |
| `AppTextStyles.*` | 〃 | 텍스트 스타일 프리셋 |
| `AppDecorations.border*` / `radius*` | 〃 | 모서리 radius (XLarge 24 / Large 16 / Medium 12 / Small 8) |
| `AppSpacing.*` / `Gaps.*` | `core/theme/app_spacing.dart` | 간격 (EdgeInsets, SizedBox) |
| `AppBorders.*` | `core/theme/app_borders.dart` | 보더 프리셋 + width 상수 |

### import 추가
```dart
import 'package:moyeo/core/theme/app_spacing.dart';  // AppSpacing, Gaps
import 'package:moyeo/core/theme/app_borders.dart';  // AppBorders (보더 width 쓸 때만)
// app_theme.dart 는 대개 이미 import 되어 있음 (AppColors, AppDecorations)
```

---

## 치환 규칙

### 1. 색상 — `isDark ? 다크 : 라이트` 분기 우선 제거 ⭐

가장 가치 높은 치환. 수동 분기가 **기존 ThemeColor와 정확히 일치**하면 단일 토큰으로 교체 → 분기 제거 + 중앙화 동시 달성.

| 발견 패턴 | 치환 | 비고 |
|---|---|---|
| `isDark ? Color(0xFF161619) : Colors.white` | `colors.surface` | surface = (white, 0xFF161619) |
| `isDark ? Color(0xFF6B6B80) : Color(0xFF9CA3AF)` | `colors.textLight` | textLight = (0xFF9CA3AF, 0xFF6B6B80) |
| `isDark ? Color(0xFF1E1E24) : Color(0xFFF3F4F6)` | `colors.catBackground` | catBackground 값 일치 |
| `isDark ? X : colors.textLight` (X=textLight 다크값) | `colors.textLight` | 한쪽이 이미 토큰이면 의심 |

**판단법**: `isDark ? A : B` 를 보면 `app_theme.dart`의 `ThemeColor(라이트, 다크)` 정의와 대조. 라이트=B·다크=A가 일치하는 토큰이 있으면 그 토큰으로.

**주의**: 치환 후 `isDark` 변수가 미사용이 되면 제거 (analyze가 `unused_local_variable` 경고).

### 2. 색상 — one-off 는 그대로 둔다

다음은 **건드리지 않는다** (정확히 매칭되는 토큰 없음 / 의도된 고정색):
- 이미지·그라데이션 위 흰 텍스트(`Colors.white`), 아바타 흰 링, 오버레이
- 배지 고정색 (`Colors.red`, `AppColors.live/upcoming`)
- 기존 토큰과 **미세하게 다른** 색 (예: 입력 fill `0xFFF9FAFB`, 닫기버튼 `0xFFF1F5F9`)
  → 통일하려면 별도 디자인 결정 필요. 임의로 토큰 신설하지 말 것.

### 3. 간격 (spacing)

| 발견 | 치환 |
|---|---|
| `SizedBox(height: 16)` | `Gaps.h16` (h2/4/6/8/10/12/14/16/20/24/32) |
| `SizedBox(width: 12)` | `Gaps.w12` (w2/4/6/8/10/12/14/16) |
| `EdgeInsets.all(16)` | `AppSpacing.all16` (all8/12/14/16/20/24) |
| `EdgeInsets.symmetric(vertical: 14)` | `AppSpacing.v14` (v12/v14, h16) |
| `EdgeInsets.symmetric(horizontal: 16, vertical: 16)` | `AppSpacing.all16` (가로=세로면 all) |
| 프리셋 없는 조합 | `EdgeInsets.symmetric(horizontal: AppSpacing.s24, vertical: AppSpacing.s16)` |
| `EdgeInsets.all(6)` (const 필요) | `const EdgeInsets.all(AppSpacing.s6)` |

**프리셋이 없으면 스칼라(`AppSpacing.sN`)로**. 없는 값(홀수 5 등)은 그대로 둔다.

### 4. 모서리 radius

| 발견 | 치환 |
|---|---|
| `BorderRadius.circular(24)` | `AppDecorations.borderXLarge` (다이얼로그/바텀시트) |
| `BorderRadius.circular(16)` | `AppDecorations.borderLarge` |
| `BorderRadius.circular(12)` | `AppDecorations.borderMedium` |
| `BorderRadius.circular(8)` | `AppDecorations.borderSmall` |
| `circular(999)` pill, `circular(14)` 버튼 | **그대로** (토큰 없음) |
| `AppCard.defaultRadius` 등 기존 토큰 | 그대로 |

### 5. 보더 width

| 발견 | 치환 |
|---|---|
| `BorderSide(..., width: 1.5)` | `width: AppBorders.widthRegular` (Thin 1 / Regular 1.5 / Thick 2) |
| `Border.all(color: colors.border)` (width 기본 1.0) | **그대로** — `AppBorders.base`는 width 1이지만 굳이 안 바꿔도 됨. 시각 변화 위험 회피 |

**주의**: `AppBorders.input/base` 등 프리셋은 기본 width가 1.5다. 기존이 `Border.all(...)`(기본 1.0)이면 프리셋으로 바꾸면 두께가 바뀐다 → 바꾸지 말 것.

---

## 작업 순서 (feature 1개 기준)

1. 폴더 내 파일별 하드코딩 빈도 측정 (color / border / spacing grep)
2. **작은 위젯부터** 치환 → 큰 화면 순
3. 파일마다: import 추가 → 색 분기 → spacing → radius → width
4. `fvm flutter analyze lib/presentation/<feature> lib/core/theme` 통과 확인
5. 미사용 `isDark` 등 정리
6. **사용자 핫리로드 시각 검증** (라이트+다크 둘 다) — 빌드·실행은 사용자 몫
7. OK → 다음 feature

## 측정 명령 (참고)
```bash
# 파일별 하드코딩 빈도
for f in $(find lib/presentation/<feature> -name "*.dart"); do
  c=$(grep -c "Colors\.\|Color(0x" "$f"); b=$(grep -c "BorderRadius.circular\|Border.all" "$f"); \
  e=$(grep -c "EdgeInsets\|SizedBox(height\|SizedBox(width" "$f"); \
  echo "$(basename $f): color=$c border=$b spacing=$e"
done
```

---

## 토큰에 없으면

- 자주 반복되는 값인데 토큰이 없다 → **토큰 먼저 추가**(app_spacing/app_borders/AppDecorations), 그 다음 치환.
  - 예: 파일럿에서 `Gaps.w2/w14`, `AppDecorations.radiusXLarge(24)` 신설.
- 1~2회만 쓰이는 특수값 → 토큰 만들지 말고 그대로.

## 금지

- one-off 색을 비슷하다고 임의 토큰으로 묶기 (디자인 결정 없이)
- 보더/모서리 값을 토큰화하면서 두께·곡률을 바꿔 시각 변화 유발
- `.freezed.dart` / `.g.dart` 수정
- 빌드·실행 (사용자가 수행)

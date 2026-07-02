# 스타일 토큰 치환 가이드

UI/로직 분리 리팩토링 중 **하드코딩 스타일 → 디자인 토큰** 치환 작업의 컨벤션.
`trip_list/` 파일럿(2026-06-22)에서 확정한 규칙. 다른 feature 적용 시 이 문서를 기준으로 한다.

> 목표: "보더/색/간격을 한 곳에 정의하고 가져다 쓰기" → 한 곳만 바꾸면 전체 반영.

---

## 토큰 자산 (어디서 가져오나)

| 토큰 | 파일 | 용도 |
|---|---|---|
| `colors.*` (`AppColors.of(context)` / `context.colors`) | `core/theme/app_theme.dart` | context 기반 동적 색상 (기본 경로) |
| `AppColors.*` | 〃 | 고정 의미색/레거시 호환 상수. 신규 themed UI에서는 사용 금지 |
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

가장 가치 높은 치환. 수동 분기가 `AppColorsExtension`의 라이트/다크 값과 일치하면 `colors.*`로 교체 → 분기 제거 + 중앙화 동시 달성.

| 발견 패턴 | 치환 | 비고 |
|---|---|---|
| `isDark ? Color(0xFF161619) : Colors.white` | `colors.surface` | surface = (white, 0xFF161619) |
| `isDark ? Color(0xFF6B6B80) : Color(0xFF9CA3AF)` | `colors.textLight` | textLight = (0xFF9CA3AF, 0xFF6B6B80) |
| `isDark ? Color(0xFF1E1E24) : Color(0xFFF3F4F6)` | `colors.catBackground` | catBackground 값 일치 |
| `isDark ? X : colors.textLight` (X=textLight 다크값) | `colors.textLight` | 한쪽이 이미 토큰이면 의심 |

**판단법**: `isDark ? A : B` 를 보면 `app_theme.dart`의 `_lightColors` / `_darkColors` 정의와 대조. 라이트=B·다크=A가 일치하는 토큰이 있으면 그 토큰으로.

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

---

## 새 페이지/화면 작성 시 참고사항

신규 화면이나 위젯을 만들 때는 아래 컨벤션을 기본으로 따른다. 기존 코드를 복사-붙여넣기 하기 전에 먼저 이 체크리스트를 확인하면 하드코딩이나 중복 위젯을 만들 가능성이 줄어든다.

### 1. 스타일은 토큰부터

새 파일 최상단에 `app_theme.dart`, 필요하면 `app_spacing.dart`, `app_borders.dart`를 import 한다.

```dart
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
```

- 색상: `AppColors.of(context).textPrimary`, `.surface`, `.border` 등을 사용. `isDark ? A : B` 분기와 정적 `AppColors.*` themed 색상 사용은 금지.
- 간격: `Gaps.h16`, `AppSpacing.all16` 등 프리셋을 먼저 찾는다. 프리셋이 없으면 `AppSpacing.sN` 스칼라를 조합.
- 모서리: `AppDecorations.borderLarge` 등 프리셋을 사용. pill(999)이나 14px 같은 특수값만 직접 `BorderRadius.circular` 사용.
- 볼더 width: `AppBorders.widthRegular`(1.5) / `widthThin`(1) / `widthThick`(2). `Border.all` 기본 width(1)과 혼동하지 않도록 주의.

### 2. 공통 위젯 우선 사용

아래 위젯들이 이미 존재한다. 비슷한 UI를 새로 만들기 전에 먼저 사용 가능한지 확인한다.

| 위젯 | 파일 | 사용처 |
|---|---|---|
| `AppCard` | `common_widgets/app_card.dart` | 카드 컨테이너. 그림자·radius·padding 통일 |
| `AppLogo` | `common_widgets/app_logo.dart` | 로고 이미지/텍스트 |
| `CustomButton` | `common_widgets/custom_button.dart` | 주요 버튼 |
| `LoadingIndicator` | `common_widgets/loading_indicator.dart` | 로딩 인디케이터 |
| `CustomDropdown` | `common_widgets/custom_dropdown.dart` | 드롭다운 |
| `AppAvatar` | `common_widgets/app_avatar.dart` | 단일 아바타 (URL/이니셜/썸네일) |
| `AppAvatarStack` | `common_widgets/app_avatar_stack.dart` | 겹쳐진 아바타 그룹 + '+N' 배지 |
| `AppSectionHeader` | `common_widgets/app_section_header.dart` | 섹션 타이틀/캡션/탭 헤더 |
| `AppEmptyState` | `common_widgets/app_empty_state.dart` | 빈 상태 메시지 + 아이콘 |
| `AppErrorState` | `common_widgets/app_error_state.dart` | 에러 메시지 + 재시도 버튼 |
| `AppChip` | `common_widgets/app_chip.dart` | 선택/필터/상태 칩. selected/disabled/destructive/compact/loading 지원 |
| `AppIconButton` | `common_widgets/app_icon_button.dart` | 아이콘 단독 버튼. 최소 44dp 터치 영역 + selected/disabled/destructive/loading 지원 |

**금지**: 위 위젯과 90% 이상 겹치는 위젯을 feature 폴터에 다시 만들지 않는다. 기존 위젯에 필요한 variant가 없으면 해당 위젯을 확장하거나 파라미터를 추가한다.

### 3. 이미지 선택은 `ImagePickerService`로

UI 코드에서 `ImagePicker`를 직접 인스턴스화하지 않는다.

```dart
final picker = getIt<ImagePickerService>();
final image = await picker.pickImage(source: ImageSource.gallery);
```

- 등록 위치: `lib/core/di/injection_container.dart`
- 추상체: `lib/domain/services/image_picker_service.dart`
- 이유: 테스트/mock 교체, 권한/압축 정책 중앙 관리

### 4. 네비게이션은 `AppRouteNavigator`로

`GoRouter.of(context).go('/some/path')` 같은 문자열 라우트는 사용하지 않는다.

```dart
context.goToTrips();
context.goToExpenseDetail(tripId, expenseId);
context.goToScheduleDetail(tripId, scheduleId);
```

- 상수/확장 정의: `lib/core/navigation/app_router.dart`
- 신규 라우트 추가 시 `AppRoutes` 상수와 `AppRouteNavigator` 확장 메서드를 함께 추가한다.

### 5. 상태/비즈니스 로직 분리

화면(`Screen`)은 다음만 담당한다.

- 위젯 조합
- 임시 UI 상태 (텍스트필드 포커스, 탭 인덱스, 체크박스 등)
- `ConsumerWidget`/`ConsumerStatefulWidget`으로 ViewModel 구독

데이터 fetch, mutation, 낙관적 업데이트, 에러/로딩 상태는 **Riverpod Notifier (ViewModel)**에 둔다. `setState`로 비즈니스 상태를 관리하지 않는다.

### 6. `AsyncValue` vs `Result` 패턴

- `AsyncValue<T>`를 직접 다루는 경우: `AppAsyncValueWidget` 사용을 검토한다.
- 대부분의 feature는 `Result<T>`나 커스텀 state 클래스를 쓴다. 이때는 `AppEmptyState` / `AppErrorState`를 조합해서 직접 그린다.
- 에러 상태에는 반드시 재시도 콜백을 연결한다. ViewModel에 refresh 메서드가 없으면 `loadWorkspace(tripId)` 등 적절한 메서드를 호출한다.

### 7. 섹션 헤더/아바타 스택은 공통화

아래 패턴이 보이면 공통 위젯으로 대체한다.

- `Row` + `Text('제목')` + `Text('더보기')` → `AppSectionHeader`
- 여러 `CircleAvatar`를 `Stack` + `Positioned`로 겹쳐서 그림 → `AppAvatarStack`
- 단일 아바타/썸네일 + 이름 이니셜 평백 → `AppAvatar`

### 8. 복사-붙여넣기 금지 항목

기존 파일에서 그대로 가져오지 말아야 할 대표적인 중복/레거시 패턴:

- `isDark ? Color(0xFF...) : Color(0xFF...)` 색상 분기
- 신규 themed UI에서 정적 `AppColors.textPrimary` / `surface` / `border` 등 사용
- `Stack` + `Positioned`로 직접 만든 아바타 overlap
- `ImagePicker().pickImage(...)` 직접 호출
- 문자열 기반 `go('/path')`
- ViewModel 없이 `setState`로 서버 데이터 변이

### 9. 신규 파일 작성 후 체크리스트

```text
□ 모든 색상이 토큰 또는 의도된 고정색(one-off)인가?
□ 모든 간격이 AppSpacing/Gaps 토큰인가?
□ 공통 위젯과 중복되는 위젯이 있는가?
□ ImagePicker를 직접 쓰지 않았는가?
□ 네비게이션이 AppRouteNavigator를 쓰는가?
□ 비즈니스 로직이 ViewModel/Repository에 있는가?
□ fvm flutter analyze 통과
□ fvm dart format 적용
```

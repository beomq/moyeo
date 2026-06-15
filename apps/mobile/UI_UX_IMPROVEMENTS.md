# Moyeo UI/UX 개선 포인트

> 기능 변경 없이 스타일/UX 레이어만 대상으로 한 감사 결과.
> 근거 수치는 2026-06-12 기준 `lib/` 전체 grep 통계.

---

## 요약 (우선순위순)

| 우선순위 | 항목 | 핵심 문제 |
|---|---|---|
| P1 | 테마 토큰 미사용 | `isDark ?` 삼항 107회, 하드코딩 hex 288회, `Colors.*` 419회 |
| P1 | `ThemeColor` value-override 핵 | 테마 전환 시 const 위젯 리페인트 보장 안 됨 |
| P1 | 폰트 웨이트 미번들 | w800/w900 사용 42회인데 SUIT는 700까지만 번들 → 전부 Bold로 렌더 |
| P1 | ColorScheme/컴포넌트 테마 부재 | M3 기본 보라 ColorScheme이 새는 중, 버튼/입력/스낵바 테마 전무 |
| P2 | 타이포 스케일 붕괴 | 인라인 fontSize 444회, 8~48px 19종 |
| P2 | 컴포넌트 일관성 | `CustomButton` 사용 2회뿐, SnackBar 77회 전부 기본 스타일 |
| P2 | 시스템 다크모드 미지원 | `ThemeMode.system` 미사용, 기본 light 고정 |
| P3 | 모션/햅틱/스켈레톤 부재 | 애니메이션 1건, HapticFeedback 0, Shimmer 0 |
| P3 | 접근성 | Semantics/tooltip 0회, fontSize 8~10px 다수 |

---

## P1. 디자인 토큰 시스템

### 1-1. `ThemeColor` 클래스 제거 (app_theme.dart:130-138)

`Color.value` getter를 전역 static(`AppColors.isDark`)으로 오버라이드하는 방식은 위험함.

- 테마 전환 시 `const` 위젯은 다시 빌드되지 않으므로 이전 테마 색이 남을 수 있음 (현재는 화면 전체 리빌드에 우연히 의존)
- `Color.lerp`, `withOpacity` 등 내부 연산은 생성자에 넘긴 `lightValue` 기준으로 동작 → 다크모드에서 파생 색상이 라이트 값으로 계산됨
- 최신 Flutter에서 `Color.value` 자체가 deprecated 경로

이미 올바른 구조인 `AppColorsExtension` + `context.colors`가 있으므로, `AppColors.primary` 같은 static 접근을 전부 `context.colors.primary`로 이관하고 `ThemeColor`는 삭제.

### 1-2. 하드코딩 컬러 → 토큰 일원화

- `isDark ? const Color(0xFF161619) : Colors.white` 패턴이 107회 반복. 전부 `context.colors.surface` 한 줄로 대체 가능
- `0xFF1E1E24`(border/catBackground), `0xFF2A2A38`(borderDark), `0xFF6B6B80`(textLight) 등 이미 토큰에 정의된 값이 화면 코드에 직접 박혀 있음
- main.dart:1021의 `0xFF F97316`(오렌지), `0xFF 2563EB`(파랑)처럼 토큰에 없는 색을 즉석 사용 → `live`/`upcoming` 같은 시맨틱 토큰으로 승격 필요
- `Colors.grey[200]`, `Colors.grey.shade300` 등 Material 기본 그레이 혼용 → 브랜드 뉴트럴(현재 Gray 계열 토큰)로 통일

### 1-3. ThemeData에 ColorScheme + 컴포넌트 테마 정의

현재 `lightTheme`/`darkTheme`에 `colorScheme`이 없어서 M3 기본 시드(보라)가 생성됨. Checkbox, Switch, DatePicker, ProgressIndicator 등 직접 스타일하지 않은 컴포넌트는 브랜드와 무관한 색으로 렌더 중.

```dart
colorScheme: ColorScheme.fromSeed(
  seedColor: Color(0xFF4F46E5),
  brightness: Brightness.light,
  surface: Colors.white,
  // ...토큰 값으로 명시 오버라이드
),
```

추가로 정의할 컴포넌트 테마 (현재 전부 없음):

- `elevatedButtonTheme` / `outlinedButtonTheme` / `textButtonTheme` — radius 12, padding, 폰트 통일
- `inputDecorationTheme` — 현재 `InputDecoration` 32회 개별 정의, `OutlineInputBorder` 58회 반복
- `snackBarTheme` — `behavior: floating`, radius, 배경색
- `dialogTheme` — `AlertDialog` 12회 모두 shape 미지정 (M3 기본 28radius와 앱의 16radius 충돌)
- `bottomNavigationBarTheme`, `dividerTheme`, `chipTheme`

이렇게 하면 화면 코드의 스타일 재정의 대부분이 삭제 가능.

---

## P1. 타이포그래피

### 2-1. 폰트 웨이트 번들 불일치 (즉시 수정 권장)

pubspec.yaml에는 SUIT 400/500/600/700만 번들되어 있는데 코드에서 `FontWeight.w800` 7회, `w900` 35회 사용 중. Flutter는 가장 가까운 웨이트로 fallback하므로 **w800/w900은 전부 700(Bold)으로 렌더되고 있음**. 의도한 위계가 화면에 존재하지 않는 상태.

선택지: (a) SUIT-ExtraBold/Heavy ttf 추가 번들, (b) 코드의 w800/w900을 w700으로 정리. 숫자 강조(금액 등)가 목적이면 (a) 권장.

### 2-2. 타이포 스케일 정의 및 강제

인라인 `fontSize` 444회, 8~48px 19종 사용. 분포: 13px(116회), 12px(93회), 14px(69회), 11px(56회), 10px(26회).

- 13 vs 14, 11 vs 12처럼 1px 차이 단계가 혼재 → 위계가 아니라 노이즈
- 8~10px 35회는 가독성 미달 (모바일 최소 11px, 본문 14~16px 권장)
- 전반적으로 본문이 13px 중심이라 앱이 "빽빽한" 인상. 본문 14~15, 캡션 12 기준으로 상향 권장

권장 스케일 (1.2~1.25 비율): `11(caption) / 13(label) / 15(body) / 18(title) / 22(headline) / 28(display)` 6단계로 고정하고, `AppTextStyles`(현재 5종 정의·실사용 3회)를 확장해 `ThemeData.textTheme`에 연결. 인라인 TextStyle 생성 금지 규칙화.

### 2-3. 웨이트 위계

`FontWeight.bold` 220회로 사실상 regular/bold 2단계만 사용 중. 번들된 500/600을 활용해 `규칙: 본문 400, 라벨 500, 강조 600, 타이틀 700`으로 세분화하면 bold 남발 없이 위계 표현 가능.

---

## P2. 컬러 디테일

- **`primaryLight` 의미 불일치**: 라이트 `0xFFEEF2F6`(회청색 배경용) vs 다크 `0xFFA89EFF`(연보라 전경용). 같은 토큰이 모드별로 배경/전경 역할이 다름 → `primaryContainer`(배경용)와 `primaryBright`(전경용)로 분리
- **시맨틱 컬러 다크 미보정**: danger/warning/info/success가 라이트·다크 동일값. 채도 높은 색은 다크 배경에서 진동하므로 다크 전용으로 한 단계 밝고 낮은 채도 변형 필요 (예: danger `EF4444` → `F87171`)
- **그림자 전략**: 라이트 `black 0.02~0.04` 그림자는 사실상 보이지 않고, 다크 `black 0.3`은 검은 배경 위라 무의미. 라이트는 alpha 0.06~0.08로 올리고, 다크는 그림자 대신 surface 명도 단계(`0xFF161619` → hover/elevated `0xFF1C1C21`)와 보더로 깊이 표현
- **순백/순흑 사용**: `Colors.white` 다수, `Colors.black.withOpacity()` 그림자 외 용도 사용처는 토큰으로 교체

---

## P2. 컴포넌트 일관성

### 버튼

- `CustomButton`이 있는데 실사용 2회(로그인 화면)뿐. 화면마다 `ElevatedButton` 17회, `TextButton` 28회 직접 스타일링
- radius가 4/6/8/10/12/14/16/18/20/24/28/99 등 13종 사용 중. `AppDecorations`에 8/12/16 토큰이 정의돼 있으나 미준수 → **4단계(8: 입력·칩 / 12: 버튼 / 16: 카드 / 999: pill)로 고정**
- `CustomButton`에 사이즈 variant(large/medium/small), loading 상태, disabled 스타일 추가 후 전 화면 적용

### SnackBar (77회)

- 전부 기본 스타일: `behavior: floating` 0회, 성공/실패 구분 없음, 다크모드 색 미지정
- `AppSnackBar.success() / .error() / .info()` 헬퍼 하나 만들어 아이콘+색+floating+radius 통일. 77곳의 톤이 한 번에 정리됨
- 에러 메시지가 `error.toString()` 노출 (`일정 추가 실패: $error` 등) → 사용자 언어로 변환 필요

### 터치 피드백

- `GestureDetector` 51회 vs `InkWell` 22회. GestureDetector는 ripple이 없어 탭 반응이 죽은 느낌 → 탭 가능한 요소는 InkWell 또는 Material 버튼으로 교체
- `height: 30`대 터치 타깃 6곳 → 최소 44px(iOS)/48px(Material) 확보

---

## P2. 다크모드 운영

- `themeModeProvider` 기본값이 `ThemeMode.light` 고정, `ThemeMode.system` 미지원. 시스템 설정 따라가기 + 사용자 선택 저장(SharedPreferences) 추가
- 테마 전환 토글이 즉시 전체 반영되는지 확인 필요 — `ThemeColor` 핵 제거(1-1)와 함께 해결됨
- iOS/Android 시스템 UI(상태바 아이콘, 내비게이션 바 색)가 테마와 동기화되는지 `SystemUiOverlayStyle` 점검

---

## P3. 모션·피드백·로딩

- 앱 전체 애니메이션 1건. 탭 전환, 카드 등장, 리스트 갱신 모두 즉시 점프 → `AnimatedSwitcher`(탭), implicit animation(상태 변화)만 추가해도 체감 품질 상승. ease-out 계열 커브, 150~250ms
- `HapticFeedback` 0회 → 삭제/완료/투표 등 주요 액션에 `lightImpact` 추가
- 로딩이 전부 `CircularProgressIndicator` → 리스트 화면(여행 목록, 일정, 지출)은 skeleton/shimmer로 교체하면 체감 속도 개선
- 스플래시 1초 인위적 딜레이(main.dart:166) 제거 또는 단축 — 세션 체크는 실제로 즉시 끝남
- 빈 상태(empty state)는 아이콘+문구만 존재 → "여행 만들기" 같은 CTA 버튼 동반 권장

---

## P3. 접근성

- `Semantics` / `semanticLabel` / `tooltip` 사용 0회 — 아이콘 단독 버튼(IconButton)에 tooltip부터 추가
- fontSize 8~10px 35곳 → 최소 11px로 상향 (2-2와 함께 해결)
- 시스템 글꼴 크기 확대(textScale) 시 레이아웃 깨짐 점검 필요 — 고정 height 컨테이너 + 고정 px 텍스트 조합 다수
- 다크모드 `textLight(0xFF6B6B80)`를 11px 이하 텍스트에 쓰는 조합은 대비 부족 — 작은 글자엔 `textSecondary` 이상 사용

---

## 구조 메모 (스타일 일관성의 근본 원인)

화면 파일이 거대해서(main.dart 1,810줄에 화면 4개, trip_schedule_detail 3,545줄, trip_expenses_tab 2,797줄) 스타일이 파일마다 복붙·변형되는 구조. 공통 위젯이 4개뿐이라 카드/칩/배지/섹션헤더가 화면마다 재구현되고 있음. 토큰 정리(P1)와 함께 `common_widgets`에 `AppCard`, `AppChip`, `SectionHeader`, `AppSnackBar`, `EmptyState`를 추출하면 이후 일관성이 유지됨.

---

## 브랜드 / 로고 / 스플래시

### 로고-앱 컬러 불일치 (P1)

- 로고 워드마크: 소문자 `moyeo`, 순수 블루 `#005CFD` (AppIcons/appstore.png 실측)
- 앱 primary: 인디고 `#4F46E5` — 로고와 다른 색
- **권장(A안)**: primary를 로고 블루 계열로 통일 — 라이트 `#1A5BF0`, 다크 `#6E9BFF`(밝고 저채도 보정). secondary는 기존 민트 `#10B981` 유지
- 대안(B안): 인디고 유지 + 로고 재제작 (코드 변경 최소, 디자인 리소스 필요)

### 스플래시

- 인앱 스플래시가 로고 이미지가 아닌 `Text('Moyeo')` (대문자 M, SUIT Bold, 인디고) — 로고와 케이스·서체·색 모두 불일치 (main.dart:184)
- 로고 에셋이 `assets/`에 없음 — 로고 SVG/PNG 번들 필요
- iOS `LaunchImage`가 1×1 빈 PNG → 네이티브 스플래시가 흰 화면. 다크모드에서 흰 화면 플래시 발생
- 1초 인위 딜레이 (main.dart:166)
- `flutter_native_splash`로 네이티브/Flutter 스플래시 일치 + 다크 대응 권장
- 앱 아이콘: 워드마크 전체 사용 중 — 소형 사이즈 가독성을 위해 심볼 분리 권장

---

## 버튼 배치 / 카드 형태

### 버튼 배치 일관성 (P2)

- 버튼 위젯 5종 혼용: ElevatedButton 17 / FilledButton 26 / TextButton 28 / OutlinedButton / CustomButton 2
- "추가" 진입 패턴 불일치: 일정·지출·사진·쇼핑 탭 FAB 사용하나 모양 제각각 (쇼핑 radius 16 명시, 일정 M3 기본형). 같은 추가인데 일정=Dialog, 지출=bottom sheet
- 저장 CTA가 스크롤 폼 맨 아래 인라인 (add_expense_screen FilledButton) → 하단 고정 바(SafeArea)로 통일
- '영수증 분석' 등 핵심 액션이 폼 중간에 위치 → 시각적 우선순위 재배치

### 카드 형태 (P2)

- `Card` 29회 vs 수동 `Container+BoxDecoration` 169회 — 카드 전부 수기 제작
- radius 16 주류이나 12/20/24 혼재
- 라이트 그림자 alpha 0.02~0.04로 사실상 무그림자, 다크는 0.5px 보더 — 모드별 깊이 문법 상이
- 공통 `AppCard` 추출: radius 16 고정, 라이트 = 그림자 alpha 0.06~0.08, 다크 = surface 명도 단계 + 보더

---

## 권장 작업 순서

1. SUIT ExtraBold/Heavy 번들 추가 또는 w800/w900 정리 — 코드 1줄 수준, 즉시 효과
2. `ThemeData`에 colorScheme + 컴포넌트 테마 정의 (기능 영향 없음)
3. `ThemeColor` 제거, `context.colors` 일원화 (기계적 치환, 화면 단위로 점진 진행 가능)
4. `AppTextStyles` 스케일 확정 → 인라인 fontSize 치환
5. `AppSnackBar` / `CustomButton` 확장 → 호출부 치환
6. `ThemeMode.system` + 테마 저장
7. 모션/햅틱/스켈레톤은 화면 리팩터링 시 점진 적용

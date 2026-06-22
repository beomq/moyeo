import 'package:flutter/widgets.dart';

/// 앱 전역 간격(spacing) 토큰.
///
/// 4px 그리드 기반. 기존 코드의 EdgeInsets / SizedBox 하드코딩 값을
/// 한 곳에서 관리하기 위한 단일 출처(single source of truth).
///
/// 사용 예) `padding: AppSpacing.all16`, `const Gaps.h16`
class AppSpacing {
  AppSpacing._();

  // 기본 스케일 (4px 그리드 + 자주 쓰는 홀수값)
  static const double s2 = 2;
  static const double s4 = 4;
  static const double s6 = 6;
  static const double s8 = 8;
  static const double s10 = 10;
  static const double s12 = 12;
  static const double s14 = 14;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;

  // 화면 기본 좌우 여백
  static const double screen = s16;

  // 자주 쓰는 EdgeInsets.all 프리셋
  static const EdgeInsets all8 = EdgeInsets.all(s8);
  static const EdgeInsets all12 = EdgeInsets.all(s12);
  static const EdgeInsets all14 = EdgeInsets.all(s14);
  static const EdgeInsets all16 = EdgeInsets.all(s16);
  static const EdgeInsets all20 = EdgeInsets.all(s20);
  static const EdgeInsets all24 = EdgeInsets.all(s24);

  // 자주 쓰는 symmetric 프리셋
  static const EdgeInsets h16 = EdgeInsets.symmetric(horizontal: s16);
  static const EdgeInsets v12 = EdgeInsets.symmetric(vertical: s12);
  static const EdgeInsets v14 = EdgeInsets.symmetric(vertical: s14);
  static const EdgeInsets chip = EdgeInsets.symmetric(
    horizontal: s8,
    vertical: s4,
  );
  static const EdgeInsets listTile = EdgeInsets.symmetric(
    horizontal: s16,
    vertical: s8,
  );
}

/// 위젯 사이 간격용 const SizedBox 모음.
///
/// `SizedBox(height: 16)` 반복을 `const Gaps.h16` 로 대체한다.
class Gaps {
  Gaps._();

  // 세로 간격
  static const Widget h2 = SizedBox(height: AppSpacing.s2);
  static const Widget h4 = SizedBox(height: AppSpacing.s4);
  static const Widget h6 = SizedBox(height: AppSpacing.s6);
  static const Widget h8 = SizedBox(height: AppSpacing.s8);
  static const Widget h10 = SizedBox(height: AppSpacing.s10);
  static const Widget h12 = SizedBox(height: AppSpacing.s12);
  static const Widget h14 = SizedBox(height: AppSpacing.s14);
  static const Widget h16 = SizedBox(height: AppSpacing.s16);
  static const Widget h20 = SizedBox(height: AppSpacing.s20);
  static const Widget h24 = SizedBox(height: AppSpacing.s24);
  static const Widget h32 = SizedBox(height: AppSpacing.s32);

  // 가로 간격
  static const Widget w2 = SizedBox(width: AppSpacing.s2);
  static const Widget w4 = SizedBox(width: AppSpacing.s4);
  static const Widget w6 = SizedBox(width: AppSpacing.s6);
  static const Widget w8 = SizedBox(width: AppSpacing.s8);
  static const Widget w10 = SizedBox(width: AppSpacing.s10);
  static const Widget w12 = SizedBox(width: AppSpacing.s12);
  static const Widget w14 = SizedBox(width: AppSpacing.s14);
  static const Widget w16 = SizedBox(width: AppSpacing.s16);
}

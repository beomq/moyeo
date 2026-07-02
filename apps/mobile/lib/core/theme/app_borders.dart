import 'package:flutter/widgets.dart';

import 'package:moyeo/core/theme/app_theme.dart';

/// 앱 전역 보더(Border) 토큰.
///
/// `Border.all(color: ..., width: ...)` 하드코딩을 한 곳에서 관리한다.
/// 색상은 고정 레거시 토큰을 사용하므로, themed UI에서는 context 기반 색상을 우선한다.
///
/// 색을 바꾸려면 [AppColors.border] 등 토큰만 수정하면 전체 반영된다.
class AppBorders {
  AppBorders._();

  // 보더 두께
  static const double widthThin = 1;
  static const double widthRegular = 1.5;
  static const double widthThick = 2;

  /// 기본 보더 (카드/컨테이너 외곽선)
  static const Border base = Border.fromBorderSide(
    BorderSide(color: AppColors.border, width: widthThin),
  );

  /// 입력 필드/강조 보더 (1.5px — 가장 많이 쓰이는 두께)
  static const Border input = Border.fromBorderSide(
    BorderSide(color: AppColors.border, width: widthRegular),
  );

  /// 위시리스트 항목 보더
  static const Border wish = Border.fromBorderSide(
    BorderSide(color: AppColors.wishBorder, width: widthRegular),
  );

  /// primary 강조 보더 (선택 상태 등)
  static const Border primary = Border.fromBorderSide(
    BorderSide(color: AppColors.primary, width: widthRegular),
  );

  /// 색/두께를 직접 지정해야 할 때의 헬퍼.
  /// 색을 생략하면 [AppColors.border]를 사용한다.
  static Border custom({Color? color, double width = widthRegular}) {
    return Border.all(color: color ?? AppColors.border, width: width);
  }
}

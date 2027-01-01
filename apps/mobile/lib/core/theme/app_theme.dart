import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/press_mark.dart';

import 'package:moyeo/core/theme/app_component_themes.dart';
export 'package:moyeo/core/theme/theme_mode_provider.dart'
    show themeModeProvider;

// ThemeExtension 정의
class AppColorsExtension extends ThemeExtension<AppColorsExtension> {
  final Color primary;

  /// 흰 글자를 얹는 채움 버튼의 활성 바탕. 글자·아이콘·선택 표시는 [primary]를 쓴다.
  final Color buttonBackground;
  final Color secondary;
  final Color background;
  final Color surface;
  final Color textPrimary;
  final Color textSecondary;
  final Color textLight;
  final Color border;
  final Color danger;
  final Color warning;
  final Color info;
  final Color success;

  final Color dangerLight;
  final Color warningLight;
  final Color infoLight;
  final Color successLight;

  final Color borderDark;
  final Color primaryLight;
  final Color wishBorder;
  final Color catBackground;
  final Color dropdownBackground;
  final Color ampmBackground;
  final Color ampmText;

  const AppColorsExtension({
    required this.primary,
    required this.buttonBackground,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.textPrimary,
    required this.textSecondary,
    required this.textLight,
    required this.border,
    required this.danger,
    required this.warning,
    required this.info,
    required this.success,
    required this.dangerLight,
    required this.warningLight,
    required this.infoLight,
    required this.successLight,
    required this.borderDark,
    required this.primaryLight,
    required this.wishBorder,
    required this.catBackground,
    required this.dropdownBackground,
    required this.ampmBackground,
    required this.ampmText,
  });

  @override
  AppColorsExtension copyWith({
    Color? primary,
    Color? buttonBackground,
    Color? secondary,
    Color? background,
    Color? surface,
    Color? textPrimary,
    Color? textSecondary,
    Color? textLight,
    Color? border,
    Color? danger,
    Color? warning,
    Color? info,
    Color? success,
    Color? dangerLight,
    Color? warningLight,
    Color? infoLight,
    Color? successLight,
    Color? borderDark,
    Color? primaryLight,
    Color? wishBorder,
    Color? catBackground,
    Color? dropdownBackground,
    Color? ampmBackground,
    Color? ampmText,
  }) {
    return AppColorsExtension(
      primary: primary ?? this.primary,
      buttonBackground: buttonBackground ?? this.buttonBackground,
      secondary: secondary ?? this.secondary,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textLight: textLight ?? this.textLight,
      border: border ?? this.border,
      danger: danger ?? this.danger,
      warning: warning ?? this.warning,
      info: info ?? this.info,
      success: success ?? this.success,
      dangerLight: dangerLight ?? this.dangerLight,
      warningLight: warningLight ?? this.warningLight,
      infoLight: infoLight ?? this.infoLight,
      successLight: successLight ?? this.successLight,
      borderDark: borderDark ?? this.borderDark,
      primaryLight: primaryLight ?? this.primaryLight,
      wishBorder: wishBorder ?? this.wishBorder,
      catBackground: catBackground ?? this.catBackground,
      dropdownBackground: dropdownBackground ?? this.dropdownBackground,
      ampmBackground: ampmBackground ?? this.ampmBackground,
      ampmText: ampmText ?? this.ampmText,
    );
  }

  @override
  AppColorsExtension lerp(ThemeExtension<AppColorsExtension>? other, double t) {
    if (other is! AppColorsExtension) return this;
    return AppColorsExtension(
      primary: Color.lerp(primary, other.primary, t)!,
      buttonBackground:
          Color.lerp(buttonBackground, other.buttonBackground, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textLight: Color.lerp(textLight, other.textLight, t)!,
      border: Color.lerp(border, other.border, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
      success: Color.lerp(success, other.success, t)!,
      dangerLight: Color.lerp(dangerLight, other.dangerLight, t)!,
      warningLight: Color.lerp(warningLight, other.warningLight, t)!,
      infoLight: Color.lerp(infoLight, other.infoLight, t)!,
      successLight: Color.lerp(successLight, other.successLight, t)!,
      borderDark: Color.lerp(borderDark, other.borderDark, t)!,
      primaryLight: Color.lerp(primaryLight, other.primaryLight, t)!,
      wishBorder: Color.lerp(wishBorder, other.wishBorder, t)!,
      catBackground: Color.lerp(catBackground, other.catBackground, t)!,
      dropdownBackground:
          Color.lerp(dropdownBackground, other.dropdownBackground, t)!,
      ampmBackground: Color.lerp(ampmBackground, other.ampmBackground, t)!,
      ampmText: Color.lerp(ampmText, other.ampmText, t)!,
    );
  }
}

// BuildContext 확장 헬퍼
extension AppThemeContext on BuildContext {
  /// 고른 것과 작은 그림의 옅은 바탕과 그 위의 강조색. 어두운 테마의 primaryLight는 밝은
  /// 강조색이라 바탕이 아니라 글자에 쓴다.
  ({Color fill, Color text}) get primaryTint =>
      Theme.of(this).brightness == Brightness.dark
          ? (fill: colors.catBackground, text: colors.primaryLight)
          : (fill: colors.primaryLight, text: colors.primary);

  AppColorsExtension get colors =>
      Theme.of(this).extension<AppColorsExtension>()!;
}

class AppColors {
  // context를 통해 현재 테마의 색상을 동적 획득하는 통로
  static AppColorsExtension of(BuildContext context) => context.colors;

  // Legacy fixed constants for non-context call sites. New themed UI must use
  // AppColors.of(context) / context.colors so dark mode resolves from ThemeData.
  static const Color primary = Color(0xFF4F46E5);
  static const Color secondary = Color(0xFF10B981);
  static const Color background = Color(0xFFF9FAFB);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF111827);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color textLight = Color(0xFF9CA3AF);
  static const Color border = Color(0xFFE5E7EB);

  static const Color borderDark = Color(0xFFD1D5DB);
  static const Color primaryLight = Color(0xFFEEF2F6);
  static const Color wishBorder = Color(0xFFE5E7EB);
  static const Color catBackground = Color(0xFFF3F4F6);
  static const Color dropdownBackground = Color(0xFFFFFFFF);
  static const Color ampmBackground = Color(0xFFF3F4F6);
  static const Color ampmText = Color(0xFF1F2937);

  static const Color danger = Color(0xFFEF4444);
  static const Color warning = Color(0xFFF59E0B);
  static const Color info = Color(0xFF3B82F6);
  static const Color success = Color(0xFF10B981);

  static const Color dangerLight = Color(0xFFFEF2F2);
  static const Color warningLight = Color(0xFFFFFBEB);
  static const Color infoLight = Color(0xFFEFF6FF);
  static const Color successLight = Color(0xFFECFDF5);

  static const Color kakaoYellow = Color(0xFFFEE500);
  static const Color kakaoText = Color(0xFF191919);

  // 여행 상태 배지 (라이트/다크 동일)
  static const Color live = Color(0xFFF97316);
  static const Color upcoming = Color(0xFF2563EB);
}

class AppTextStyles {
  static const TextStyle titleLarge = TextStyle(
    fontFamily: 'SUIT',
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );

  static const TextStyle titleMedium = TextStyle(
    fontFamily: 'SUIT',
    fontSize: 18,
    fontWeight: FontWeight.w700,
    height: 1.35,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: 'SUIT',
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );

  static const TextStyle bodySmall = TextStyle(
    fontFamily: 'SUIT',
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: 'SUIT',
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  static TextTheme textTheme(AppColorsExtension colors) {
    return TextTheme(
      displayLarge: titleLarge.copyWith(
        fontSize: 32,
        color: colors.textPrimary,
      ),
      displayMedium: titleLarge.copyWith(
        fontSize: 28,
        color: colors.textPrimary,
      ),
      displaySmall: titleLarge.copyWith(color: colors.textPrimary),
      headlineLarge: titleLarge.copyWith(
        fontSize: 22,
        color: colors.textPrimary,
      ),
      headlineMedium: titleMedium.copyWith(color: colors.textPrimary),
      headlineSmall: titleMedium.copyWith(
        fontSize: 17,
        color: colors.textPrimary,
      ),
      titleLarge: titleMedium.copyWith(fontSize: 20, color: colors.textPrimary),
      titleMedium: titleMedium.copyWith(
        fontSize: 16,
        color: colors.textPrimary,
      ),
      titleSmall: titleMedium.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: colors.textPrimary,
      ),
      bodyLarge: bodyMedium.copyWith(fontSize: 16, color: colors.textPrimary),
      bodyMedium: bodyMedium.copyWith(color: colors.textPrimary),
      bodySmall: bodySmall.copyWith(color: colors.textSecondary),
      labelLarge: bodyMedium.copyWith(
        fontWeight: FontWeight.w600,
        color: colors.textPrimary,
      ),
      labelMedium: caption.copyWith(color: colors.textSecondary),
      labelSmall: caption.copyWith(fontSize: 11, color: colors.textLight),
    );
  }

  static TextStyle appBarTitle(AppColorsExtension colors) {
    return titleMedium.copyWith(
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );
  }
}

const _lightColors = AppColorsExtension(
  primary: Color(0xFF4F46E5),
  buttonBackground: Color(0xFF4F46E5),
  secondary: Color(0xFF10B981),
  background: Color(0xFFF9FAFB),
  surface: Colors.white,
  textPrimary: Color(0xFF111827),
  textSecondary: Color(0xFF6B7280),
  textLight: Color(0xFF9CA3AF),
  border: Color(0xFFE5E7EB),
  danger: Color(0xFFEF4444),
  warning: Color(0xFFF59E0B),
  info: Color(0xFF3B82F6),
  success: Color(0xFF10B981),
  dangerLight: Color(0xFFFEF2F2),
  warningLight: Color(0xFFFFFBEB),
  infoLight: Color(0xFFEFF6FF),
  successLight: Color(0xFFECFDF5),
  borderDark: Color(0xFFD1D5DB),
  primaryLight: Color(0xFFEEF2F6),
  wishBorder: Color(0xFFE5E7EB),
  catBackground: Color(0xFFF3F4F6),
  dropdownBackground: Colors.white,
  ampmBackground: Color(0xFFF3F4F6),
  ampmText: Color(0xFF1F2937),
);

const _darkColors = AppColorsExtension(
  primary: Color(0xFF6B66CC),
  buttonBackground: Color(0xFF6051D5),
  secondary: Color(0xFF10B981),
  background: Color(0xFF0D0D0F),
  surface: Color(0xFF161619),
  textPrimary: Color(0xFFE8E8F0),
  textSecondary: Color(0xFF9090A8),
  textLight: Color(0xFF6B6B80),
  border: Color(0xFF1E1E24),
  danger: Color(0xFFEF4444),
  warning: Color(0xFFF59E0B),
  info: Color(0xFF3B82F6),
  success: Color(0xFF10B981),
  dangerLight: Color(0xFF2D1414),
  warningLight: Color(0xFF2D2214),
  infoLight: Color(0xFF14202D),
  successLight: Color(0xFF142D20),
  borderDark: Color(0xFF2A2A38),
  primaryLight: Color(0xFFA89EFF),
  wishBorder: Color(0x337B6EF6),
  catBackground: Color(0xFF1E1E24),
  dropdownBackground: Color(0xFF1A1A22),
  ampmBackground: Color(0xFF1E1E24),
  ampmText: Color(0xFFE8E8F0),
);

ThemeData _baseTheme({
  required Brightness brightness,
  required AppColorsExtension colors,
}) {
  return ThemeData(
    useMaterial3: true,
    // 안드로이드에서도 원이 퍼지지 않는다.
    splashFactory: NoSplash.splashFactory,
    highlightColor: PressMark.plain(brightness),
    brightness: brightness,
    fontFamily: 'SUIT',
    primaryColor: colors.primary,
    scaffoldBackgroundColor: colors.background,
    cardColor: colors.surface,
    textTheme: AppTextStyles.textTheme(colors),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      elevation: 0,
      scrolledUnderElevation: 0,
      // iconTheme에 색을 적으면 AppBar가 뒤로 버튼의 누름 색을 새로 만든다. 적지
      // 않아도 같은 색(onSurface)이다.
      actionsIconTheme: IconThemeData(color: colors.textPrimary),
      titleTextStyle: AppTextStyles.appBarTitle(colors),
    ),
    extensions: [colors],
  );
}

class AppDecorations {
  static const double radiusXLarge = 24.0; // 다이얼로그/바텀시트
  static const double radiusLarge = 16.0;
  static const double radiusMedium = 12.0;
  static const double radiusSmall = 8.0;

  static BorderRadius borderXLarge = BorderRadius.circular(radiusXLarge);
  static BorderRadius borderLarge = BorderRadius.circular(radiusLarge);
  static BorderRadius borderMedium = BorderRadius.circular(radiusMedium);
  static BorderRadius borderSmall = BorderRadius.circular(radiusSmall);

  static List<BoxShadow> cardShadow(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return [
      BoxShadow(
        color:
            isDark
                ? Colors.black.withValues(alpha: 0.3)
                : Colors.black.withValues(alpha: 0.07),
        blurRadius: 14,
        offset: const Offset(0, 4),
      ),
    ];
  }
}

// 라이트 테마 정의
final lightTheme = AppComponentThemes.apply(
  dark: false,
  buttonBackground: _lightColors.buttonBackground,
  _baseTheme(brightness: Brightness.light, colors: _lightColors),
);

// 다크 테마 정의 (HTML 시안 반영)
final darkTheme = AppComponentThemes.apply(
  dark: true,
  buttonBackground: _darkColors.buttonBackground,
  _baseTheme(brightness: Brightness.dark, colors: _darkColors),
);

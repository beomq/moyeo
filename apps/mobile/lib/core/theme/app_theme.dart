import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_component_themes.dart';
export 'package:moyeo/core/theme/theme_mode_provider.dart'
    show themeModeProvider;

// ThemeExtension 정의
class AppColorsExtension extends ThemeExtension<AppColorsExtension> {
  final Color primary;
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
  AppColorsExtension get colors =>
      Theme.of(this).extension<AppColorsExtension>()!;
}

// 런타임에 다크/라이트 값을 동적으로 가지는 const Color 클래스 정의
class ThemeColor extends Color {
  final int lightValue;
  final int darkValue;

  const ThemeColor(this.lightValue, this.darkValue) : super(lightValue);

  @override
  int get value => AppColors.isDark ? darkValue : lightValue;
}

class AppColors {
  // 글로벌 테마 상태 보관
  static ThemeMode globalThemeMode = ThemeMode.light;

  static bool get isDark => globalThemeMode == ThemeMode.dark;

  // context를 통해 현재 테마의 색상을 동적 획득하는 통로
  static AppColorsExtension of(BuildContext context) => context.colors;

  // 모든 테마 가변 변수들을 const ThemeColor 상수로 정의하여 const 컴파일 에러 해결!
  static const Color primary = ThemeColor(0xFF4F46E5, 0xFF6B66CC);
  static const Color secondary = ThemeColor(0xFF10B981, 0xFF10B981);
  static const Color background = ThemeColor(0xFFF9FAFB, 0xFF0D0D0F);
  static const Color surface = ThemeColor(0xFFFFFFFF, 0xFF161619);
  static const Color textPrimary = ThemeColor(0xFF111827, 0xFFE8E8F0);
  static const Color textSecondary = ThemeColor(0xFF6B7280, 0xFF9090A8);
  static const Color textLight = ThemeColor(0xFF9CA3AF, 0xFF6B6B80);
  static const Color border = ThemeColor(0xFFE5E7EB, 0xFF1E1E24);

  static const Color borderDark = ThemeColor(0xFFD1D5DB, 0xFF2A2A38);
  static const Color primaryLight = ThemeColor(0xFFEEF2F6, 0xFFA89EFF);
  static const Color wishBorder = ThemeColor(0xFFE5E7EB, 0x337B6EF6);
  static const Color catBackground = ThemeColor(0xFFF3F4F6, 0xFF1E1E24);
  static const Color dropdownBackground = ThemeColor(0xFFFFFFFF, 0xFF1A1A22);
  static const Color ampmBackground = ThemeColor(0xFFF3F4F6, 0xFF1E1E24);
  static const Color ampmText = ThemeColor(0xFF1F2937, 0xFFE8E8F0);

  static const Color danger = Color(0xFFEF4444);
  static const Color warning = Color(0xFFF59E0B);
  static const Color info = Color(0xFF3B82F6);
  static const Color success = Color(0xFF10B981);

  static const Color dangerLight = ThemeColor(0xFFFEF2F2, 0xFF2D1414);
  static const Color warningLight = ThemeColor(0xFFFFFBEB, 0xFF2D2214);
  static const Color infoLight = ThemeColor(0xFFEFF6FF, 0xFF14202D);
  static const Color successLight = ThemeColor(0xFFECFDF5, 0xFF142D20);

  static const Color kakaoYellow = Color(0xFFFEE500);
  static const Color kakaoText = Color(0xFF191919);

  // 여행 상태 배지 (라이트/다크 동일)
  static const Color live = Color(0xFFF97316);
  static const Color upcoming = Color(0xFF2563EB);
}

class AppTextStyles {
  static const TextStyle titleLarge = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );

  static const TextStyle titleMedium = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontSize: 15,
    color: AppColors.textPrimary,
  );

  static const TextStyle bodySmall = TextStyle(
    fontSize: 14,
    color: AppColors.textSecondary,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 12,
    color: AppColors.textLight,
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
  ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: 'SUIT',
    primaryColor: const Color(0xFF4F46E5),
    scaffoldBackgroundColor: const Color(0xFFF9FAFB),
    cardColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      iconTheme: IconThemeData(color: Color(0xFF111827)),
      titleTextStyle: TextStyle(
        color: Color(0xFF111827),
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    ),
    extensions: const [
      AppColorsExtension(
        primary: Color(0xFF4F46E5),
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
      ),
    ],
  ),
);

// 다크 테마 정의 (HTML 시안 반영)
final darkTheme = AppComponentThemes.apply(
  dark: true,
  ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: 'SUIT',
    primaryColor: const Color(0xFF6B66CC),
    scaffoldBackgroundColor: const Color(0xFF0D0D0F),
    cardColor: const Color(0xFF161619),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF161619),
      elevation: 0,
      scrolledUnderElevation: 0,
      iconTheme: IconThemeData(color: Color(0xFFE8E8F0)),
      titleTextStyle: TextStyle(
        color: Color(0xFFE8E8F0),
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    ),
    extensions: const [
      AppColorsExtension(
        primary: Color(0xFF6B66CC),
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
      ),
    ],
  ),
);

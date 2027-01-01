import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/press_mark.dart';

/// 컴포넌트 테마 빌더 — app_theme.dart의 lightTheme/darkTheme 전용.
/// 버튼/카드/다이얼로그/바텀시트/스낵바/FAB 스타일을 한 곳에서 정의한다.
class AppComponentThemes {
  AppComponentThemes._();

  static const double radiusButton = 12;
  static const double radiusCard = 16;
  static const double radiusDialog = 20;
  static const double radiusSheet = 24;

  static final ColorScheme lightColorScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF4F46E5),
    brightness: Brightness.light,
    // Flutter 3.41에서 바뀐 Material 3의 라이트 전경색을 3.38과 맞춘다.
    onPrimaryContainer: const Color(0xFF16134A),
    onSecondaryContainer: const Color(0xFF1A1A2C),
    onTertiaryContainer: const Color(0xFF2F1123),
    onErrorContainer: const Color(0xFF410002),
    primary: const Color(0xFF4F46E5),
    onPrimary: Colors.white,
    secondary: const Color(0xFF10B981),
    onSecondary: Colors.white,
    surface: Colors.white,
    onSurface: const Color(0xFF111827),
    error: const Color(0xFFEF4444),
    outline: const Color(0xFFE5E7EB),
  );

  static final ColorScheme darkColorScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF4F46E5),
    brightness: Brightness.dark,
    primary: const Color(0xFF7B6EF6),
    onPrimary: Colors.white,
    secondary: const Color(0xFF10B981),
    onSecondary: Colors.white,
    surface: const Color(0xFF161619),
    onSurface: const Color(0xFFE8E8F0),
    error: const Color(0xFFEF4444),
    outline: const Color(0xFF2A2A38),
  );

  static ThemeData apply(
    ThemeData base, {
    required bool dark,
    required Color buttonBackground,
  }) {
    final scheme = dark ? darkColorScheme : lightColorScheme;
    final p = dark ? _darkPalette : _lightPalette;
    final mark = PressMark.plain(base.brightness);
    final overlay = PressMark.overlay(mark);

    const buttonTextStyle = TextStyle(
      fontFamily: 'SUIT',
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radiusButton),
    );

    return base.copyWith(
      colorScheme: scheme,
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: buttonBackground,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: p.disabledBg,
          disabledForegroundColor: p.disabledFg,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(64, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: buttonTextStyle,
          shape: buttonShape,
        ).pressedWith(PressMark.onStrong),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: buttonBackground,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: p.disabledBg,
          disabledForegroundColor: p.disabledFg,
          minimumSize: const Size(64, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: buttonTextStyle,
          shape: buttonShape,
        ).pressedWith(PressMark.onStrong),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          disabledForegroundColor: p.disabledFg,
          side: BorderSide(color: p.border),
          minimumSize: const Size(64, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: buttonTextStyle,
          shape: buttonShape,
        ).pressedWith(mark),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          disabledForegroundColor: p.disabledFg,
          textStyle: buttonTextStyle,
          shape: buttonShape,
        ).pressedWith(mark),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(overlayColor: overlay),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(overlayColor: overlay),
      ),
      checkboxTheme: CheckboxThemeData(overlayColor: overlay),
      radioTheme: RadioThemeData(overlayColor: overlay),
      switchTheme: SwitchThemeData(overlayColor: overlay),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: scheme.surface,
        rangePickerBackgroundColor: scheme.surface,
        // 헤더가 투명하면 상태 표시줄의 글자가 밝은 바탕에서도 흰색이 된다.
        rangePickerHeaderBackgroundColor: scheme.surface,
        rangePickerHeaderHeadlineStyle: base.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
        dayOverlayColor: _dateOverlay(mark),
        yearOverlayColor: _dateOverlay(mark),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCard),
          side: dark ? BorderSide(color: p.border) : BorderSide.none,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusDialog),
        ),
        titleTextStyle: TextStyle(
          fontFamily: 'SUIT',
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
        contentTextStyle: TextStyle(
          fontFamily: 'SUIT',
          fontSize: 15,
          height: 1.5,
          color: p.textSecondary,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            dark ? const Color(0xFF25252D) : const Color(0xFF111827),
        contentTextStyle: const TextStyle(
          fontFamily: 'SUIT',
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        modalBackgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: p.border,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(radiusSheet),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCard),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
    );
  }
}

/// 고른 날짜는 진한 보라로 칠한다.
WidgetStateProperty<Color?> _dateOverlay(Color mark) =>
    WidgetStateProperty.resolveWith(
      (states) => switch (states.contains(WidgetState.pressed)) {
        false => null,
        true when states.contains(WidgetState.selected) => PressMark.onStrong,
        true => mark,
      },
    );

class _Palette {
  final Color textPrimary;
  final Color textSecondary;
  final Color border;
  final Color disabledBg;
  final Color disabledFg;

  const _Palette({
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.disabledBg,
    required this.disabledFg,
  });
}

const _lightPalette = _Palette(
  textPrimary: Color(0xFF111827),
  textSecondary: Color(0xFF6B7280),
  border: Color(0xFFE5E7EB),
  disabledBg: Color(0xFFE5E7EB),
  disabledFg: Color(0xFF9CA3AF),
);

const _darkPalette = _Palette(
  textPrimary: Color(0xFFE8E8F0),
  textSecondary: Color(0xFF9090A8),
  border: Color(0xFF2A2A38),
  disabledBg: Color(0xFF1E1E24),
  disabledFg: Color(0xFF6B6B80),
);

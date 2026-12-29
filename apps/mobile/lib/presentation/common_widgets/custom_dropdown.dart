// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';
import 'package:dropdown_button2/dropdown_button2.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

/// 앱 공통 드롭다운. dropdown_button2 기반으로 다크모드·라운드·부드러운
/// 펼침 메뉴를 일관되게 제공한다. raw [DropdownButtonFormField] 대체용.
class CustomDropdownFormField<T> extends StatelessWidget {
  final T? value;
  final String? hintText;
  final Widget? hint;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final FormFieldValidator<T>? validator;
  final InputDecoration? decoration;
  final Widget? icon;
  final double? buttonHeight;
  final EdgeInsetsGeometry? buttonPadding;
  final double? iconSize;
  final double? borderRadius;
  final DropdownButtonBuilder? selectedItemBuilder;

  CustomDropdownFormField({
    super.key,
    this.value,
    this.hintText,
    this.hint,
    required this.items,
    this.onChanged,
    this.validator,
    this.decoration,
    this.icon,
    this.buttonHeight,
    this.buttonPadding,
    this.iconSize,
    this.borderRadius,
    this.selectedItemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final r = borderRadius ?? 16.0;
    final fillColor = effectiveFillColor(colors, isDark);

    final effectiveDecoration = decoration ?? const InputDecoration();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: effectiveDecoration.fillColor ?? fillColor,
        borderRadius: BorderRadius.circular(r),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: DropdownButtonFormField2<T>(
          value: value,
          isExpanded: true,
          decoration: effectiveDecoration.copyWith(
            contentPadding: EdgeInsets.zero,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(r),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(r),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(r),
              borderSide: BorderSide(
                color: colors.primary,
                width: AppBorders.widthRegular,
              ),
            ),
            // 바탕은 눌림 표시보다 아래에 있어야 해서 바깥에서 칠한다.
            filled: false,
          ),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: colors.textPrimary,
          ),
          hint:
              hint ??
              (hintText != null
                  ? Text(hintText!, style: AppTextStyles.bodySmall)
                  : null),
          items: items,
          // 선택값은 DropdownMenuItem 기본 패딩(좌우 32px) 없이 렌더링한다.
          // 좁은 버튼(오전/오후·통화 등)에서 텍스트가 세로로 줄바꿈되는 것을 방지.
          selectedItemBuilder:
              selectedItemBuilder ??
              (context) => [
                for (final item in items)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    heightFactor: 1.0,
                    child: item.child,
                  ),
              ],
          onChanged: onChanged,
          validator: validator,
          buttonStyleData: ButtonStyleData(
            height: buttonHeight ?? 52,
            padding: buttonPadding ?? AppSpacing.h16,
          ),
          iconStyleData: IconStyleData(
            icon:
                icon ??
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: colors.textSecondary,
                ),
            iconSize: iconSize ?? 22,
          ),
          dropdownStyleData: DropdownStyleData(
            maxHeight: 320,
            offset: const Offset(0, -4),
            elevation: 0,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(r),
              color: colors.surface,
              border: Border.all(color: colors.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.1),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
          ),
          menuItemStyleData: MenuItemStyleData(
            height: 48,
            // 메뉴 항목 패딩의 절반이 선택값 버튼의 추가 inset으로 들어간다.
            // 좁은 버튼(오전/오후·통화 등)에서 선택 텍스트가 세로로 줄바꿈되지
            // 않도록 기본 패딩(좌우 16)을 줄인다.
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s4),
            selectedMenuItemBuilder:
                (context, child) => Container(
                  color: colors.primary.withValues(alpha: isDark ? 0.18 : 0.10),
                  alignment: AlignmentDirectional.centerStart,
                  child: child,
                ),
          ),
        ),
      ),
    );
  }

  Color effectiveFillColor(AppColorsExtension colors, bool isDark) {
    return isDark ? colors.border : colors.background;
  }
}

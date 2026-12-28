import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class ScheduleDateSelector extends StatefulWidget {
  final List<DateTime> days;
  final String selectedDate;
  final ValueChanged<String> onSelect;
  final bool showUndated;
  final bool showOutside;

  const ScheduleDateSelector({
    super.key,
    required this.days,
    required this.selectedDate,
    required this.onSelect,
    this.showUndated = false,
    this.showOutside = false,
  });

  @override
  State<ScheduleDateSelector> createState() => _ScheduleDateSelectorState();
}

class _ScheduleDateSelectorState extends State<ScheduleDateSelector> {
  final _scroll = ScrollController();
  final _selected = GlobalKey();
  bool _reveal = true;
  bool _touching = false;
  String? _tapped;

  @override
  void didUpdateWidget(ScheduleDateSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedDate != widget.selectedDate) {
      _reveal = widget.selectedDate != _tapped && !_touching;
    }
    _tapped = null;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _select(String date) {
    _tapped = date;
    widget.onSelect(date);
  }

  void _revealSelection(RenderFlex row, double width) {
    if (!_reveal || width <= 0 || !_scroll.hasClients) return;
    _reveal = false;
    final position = _scroll.position;
    if (_touching || position.isScrollingNotifier.value) return;
    final chip = _selected.currentContext?.findRenderObject();
    if (chip is! RenderBox || chip.parent != row) return;
    final left = (chip.parentData! as FlexParentData).offset.dx;
    final start =
        row.textDirection == TextDirection.rtl
            ? row.size.width - left - chip.size.width
            : left;
    final end = start + chip.size.width;
    if (start < position.pixels || end > position.pixels + width) {
      position.correctBy((start + end - width) / 2 - position.pixels);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedDate = widget.selectedDate;
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWishlistSelected = selectedDate == 'wishlist';

    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s20,
        vertical: AppSpacing.s8,
      ),
      padding: const EdgeInsets.all(AppSpacing.s4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppDecorations.borderLarge,
        border: Border.all(color: colors.border),
      ),
      child: Listener(
        onPointerDown: (_) => _touching = true,
        onPointerUp: (_) => _touching = false,
        onPointerCancel: (_) => _touching = false,
        child: LayoutBuilder(
          builder:
              (context, constraints) => SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                child: _DateRow(
                  reveal: (row) => _revealSelection(row, constraints.maxWidth),
                  children: [
                    // 1. 위시리스트 (가고 싶은 곳) 칩
                    Padding(
                      key: isWishlistSelected ? _selected : null,
                      padding: const EdgeInsets.only(right: AppSpacing.s4),
                      child: PressInk(
                        onTap: () => _select('wishlist'),
                        decoration: BoxDecoration(
                          color:
                              isWishlistSelected
                                  ? colors.primary
                                  : Colors.transparent,
                          borderRadius: AppDecorations.borderMedium,
                        ),
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 78),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s10,
                            vertical: AppSpacing.s8,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.favorite,
                                color:
                                    isWishlistSelected
                                        ? Colors.white
                                        : (isDark
                                            ? colors.dangerLight
                                            : colors.danger),
                                size: 11,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '가고 싶은 곳',
                                style: AppTextStyles.caption.copyWith(
                                  color:
                                      isWishlistSelected
                                          ? Colors.white
                                          : colors.textSecondary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    for (final (key, label) in [
                      if (widget.showUndated) (undatedScheduleDateKey, '날짜 미정'),
                      if (widget.showOutside) (outsideScheduleDateKey, '기간 밖'),
                    ])
                      Padding(
                        key: selectedDate == key ? _selected : null,
                        padding: const EdgeInsets.only(right: AppSpacing.s4),
                        child: Semantics(
                          onTap: () => _select(key),
                          child: TouchArea(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: AppIconButton.minTouchTarget,
                              ),
                              child: Center(
                                widthFactor: 1,
                                heightFactor: 1,
                                child: TouchTarget(
                                  child: PressInk(
                                    onTap: () => _select(key),
                                    decoration: BoxDecoration(
                                      color:
                                          selectedDate == key
                                              ? colors.primary
                                              : Colors.transparent,
                                      borderRadius: AppDecorations.borderMedium,
                                    ),
                                    excludeFromSemantics: true,
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minWidth: 70,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s10,
                                        vertical: AppSpacing.s8,
                                      ),
                                      child: Text(
                                        label,
                                        style: AppTextStyles.caption.copyWith(
                                          color:
                                              selectedDate == key
                                                  ? Colors.white
                                                  : colors.textSecondary,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    // 2. 날짜 칩들
                    ...widget.days.map((day) {
                      final key = dateKey(day);
                      final selected = key == selectedDate;
                      return Padding(
                        key: selected ? _selected : null,
                        padding: const EdgeInsets.only(right: AppSpacing.s4),
                        child: PressInk(
                          onTap: () => _select(key),
                          decoration: BoxDecoration(
                            color:
                                selected ? colors.primary : Colors.transparent,
                            borderRadius: AppDecorations.borderMedium,
                          ),
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 54),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.s10,
                              vertical: AppSpacing.s8,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  weekdayKo(day),
                                  style: AppTextStyles.caption.copyWith(
                                    color:
                                        selected
                                            ? Colors.white
                                            : colors.textLight,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${day.day}', // 월은 뺌
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color:
                                        selected
                                            ? Colors.white
                                            : colors.textSecondary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
        ),
      ),
    );
  }
}

// SingleChildScrollView가 첫 화면을 그리기 전에 실제 칸 너비로 보정한다.
// 화면을 먼저 그린 뒤 jumpTo하면 한 프레임 동안 첫날이 보인다.
class _DateRow extends Row {
  const _DateRow({required super.children, required this.reveal});

  final void Function(RenderFlex row) reveal;

  @override
  RenderFlex createRenderObject(BuildContext context) =>
      _RenderDateRow(textDirection: Directionality.of(context), reveal: reveal);

  @override
  void updateRenderObject(BuildContext context, _RenderDateRow renderObject) {
    super.updateRenderObject(context, renderObject);
    renderObject.reveal = reveal;
  }
}

class _RenderDateRow extends RenderFlex {
  _RenderDateRow({required super.textDirection, required this.reveal})
    : super(direction: Axis.horizontal);

  void Function(RenderFlex row) reveal;

  @override
  void performLayout() {
    super.performLayout();
    reveal(this);
  }
}

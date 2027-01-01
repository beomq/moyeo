import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/dashboard/widgets/whole_word_text.dart';

const _touchTarget = 44.0;

/// 시기마다 홈의 맨 위에 오는 카드의 틀.
class DashboardPhaseCard extends StatelessWidget {
  const DashboardPhaseCard({
    super.key,
    required this.title,
    this.note,
    required this.children,
    this.onViewAllSchedules,
  });

  final String title;
  final String? note;
  final List<Widget> children;
  final VoidCallback? onViewAllSchedules;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s20,
        0,
        AppSpacing.s20,
        AppSpacing.s6,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _touchTarget),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 16,
                    color: colors.textPrimary,
                  ),
                  Gaps.w6,
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.s8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (note case final note?)
                          Text(
                            note,
                            style: AppTextStyles.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (onViewAllSchedules != null)
                    Semantics(
                      container: true,
                      button: true,
                      label: '오늘 일정 전체보기',
                      child: InkWell(
                        onTap: onViewAllSchedules,
                        borderRadius: AppDecorations.borderSmall,
                        child: ExcludeSemantics(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: _touchTarget,
                            ),
                            child: Row(
                              children: [
                                Gaps.w8,
                                Text(
                                  '전체보기',
                                  style: AppTextStyles.caption.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.primary,
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right,
                                  size: 14,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// 카드에서 가장 먼저 읽는 칸. [onTap]이 있으면 다른 탭을 여는 버튼이 된다.
class DashboardPhaseHighlight extends StatelessWidget {
  const DashboardPhaseHighlight({
    super.key,
    required this.leading,
    required this.children,
    this.onTap,
  });

  static TextStyle captionStyle(BuildContext context) => AppTextStyles.caption
      .copyWith(fontWeight: FontWeight.bold, color: context.colors.primary);

  /// 남은 날이나 시각처럼 짧고 가장 먼저 읽는 값.
  static TextStyle valueStyle(BuildContext context) =>
      AppTextStyles.titleLarge.copyWith(color: context.colors.primary);

  static TextStyle detailStyle(BuildContext context) =>
      AppTextStyles.caption.copyWith(color: context.colors.textPrimary);

  final Widget leading;
  final List<Widget> children;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: Material(
          color: colors.primary.withValues(alpha: 0.08),
          borderRadius: AppDecorations.borderLarge,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppDecorations.borderLarge,
            child: Container(
              constraints: const BoxConstraints(minHeight: 96),
              padding: AppSpacing.all12,
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: AppDecorations.borderMedium,
                    child: Container(
                      width: 60,
                      height: 60,
                      color: colors.surface,
                      child: leading,
                    ),
                  ),
                  Gaps.w14,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: children,
                    ),
                  ),
                  if (onTap != null)
                    Icon(Icons.chevron_right, size: 18, color: colors.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 카드 아래쪽의 누르는 한 줄. [expanded]가 있으면 다른 탭으로 가지 않고 그
/// 자리에서 펼치고 접는다.
class DashboardPhaseAction extends StatelessWidget {
  const DashboardPhaseAction({
    super.key,
    required this.label,
    required this.onTap,
    this.expanded,
  });

  final String label;
  final VoidCallback? onTap;
  final bool? expanded;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: expanded,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppDecorations.borderSmall,
          child: Container(
            constraints: const BoxConstraints(minHeight: _touchTarget),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12,
              vertical: AppSpacing.s4,
            ),
            child: Row(
              children: [
                Expanded(
                  child: WholeWordText(
                    label,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.primary,
                    ),
                  ),
                ),
                Gaps.w8,
                Icon(
                  switch (expanded) {
                    null => Icons.chevron_right,
                    false => Icons.expand_more,
                    true => Icons.expand_less,
                  },
                  size: 18,
                  color: colors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';

class ScheduleHeader extends StatelessWidget {
  final bool isViewer;
  final VoidCallback onOpenReorder;

  const ScheduleHeader({
    super.key,
    required this.isViewer,
    required this.onOpenReorder,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      color: colors.surface,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '시간별 타임라인',
              style: TextStyle(
                fontSize: 18,
                color: colors.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (!isViewer) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenReorder,
              child: Container(
                constraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E1E24)
                      : const Color(0xFFF1F4FD),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  '순서 변경',
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

enum MemberAction { editor, viewer, transfer, remove }

class MemberRow extends StatelessWidget {
  const MemberRow({
    super.key,
    required this.member,
    required this.isMe,
    this.onManage,
  });
  final TripMember member;
  final bool isMe;
  final VoidCallback? onManage;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final (role, background, text) = switch (member.role) {
      'owner' => ('여행장', colors.warningLight, colors.warning),
      'editor' => ('메이트', colors.infoLight, colors.info),
      _ => ('게스트', colors.catBackground, colors.textSecondary),
    };
    final decoration = BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: colors.border),
    );
    final child = Padding(
      padding:
          onManage == null
              ? AppSpacing.all16
              : const EdgeInsets.fromLTRB(15, 15, 9, 15),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.catBackground,
              borderRadius: AppDecorations.borderMedium,
            ),
            alignment: Alignment.center,
            child: Text(
              member.name.characters.firstOrNull ?? '',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
                height: 1.2,
              ),
            ),
          ),
          Gaps.w12,
          Expanded(
            child: Text(
              member.name + (isMe ? ' (나)' : ''),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.of(context).textPrimary,
              ),
            ),
          ),
          Gaps.w12,
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12,
              vertical: AppSpacing.s6,
            ),
            decoration: BoxDecoration(
              color: background,
              borderRadius: AppDecorations.borderSmall,
            ),
            child: Text(
              role,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: text,
              ),
            ),
          ),
          if (onManage != null) ...[
            Gaps.w4,
            Icon(Icons.chevron_right, size: 20, color: colors.textSecondary),
          ],
        ],
      ),
    );
    if (onManage == null) {
      return Container(decoration: decoration, child: child);
    }
    return PressInk(
      key: Key('manage-${member.id}'),
      decoration: decoration,
      onTap: onManage,
      canRequestFocus: true,
      child: child,
    );
  }
}

Future<MemberAction?> chooseMemberAction(
  BuildContext context,
  TripMember member,
) {
  final colors = AppColors.of(context);
  final danger = colors.danger;
  final label = AppTextStyles.bodyMedium.copyWith(
    fontWeight: FontWeight.w600,
    color: colors.textPrimary,
  );
  return showModalBottomSheet<MemberAction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: colors.surface,
    showDragHandle: true,
    builder: (sheet) {
      void act(MemberAction action) {
        if (ModalRoute.of(sheet)?.isCurrent == true) {
          Navigator.pop(sheet, action);
        }
      }

      Widget role(MemberAction value, String name, String note) => ListTile(
        minTileHeight: 60,
        selected: member.role == value.name,
        leading: Icon(
          member.role == value.name
              ? Icons.radio_button_checked
              : Icons.radio_button_off,
          color:
              member.role == value.name ? colors.primary : colors.textSecondary,
        ),
        title: Text(name, style: label),
        subtitle: Text(
          note,
          style: AppTextStyles.caption.copyWith(color: colors.textSecondary),
        ),
        onTap: () => act(value),
      );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  member.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              role(MemberAction.editor, '메이트', '넣고 고치고 지울 수 있어요'),
              role(MemberAction.viewer, '게스트', '볼 수만 있어요'),
              Divider(height: 17, color: colors.border),
              ListTile(
                minTileHeight: 52,
                leading: Icon(Icons.swap_horiz, color: colors.textPrimary),
                title: Text('여행장 넘기기', style: label),
                onTap: () => act(MemberAction.transfer),
              ),
              ListTile(
                minTileHeight: 52,
                leading: Icon(Icons.person_remove_outlined, color: danger),
                title: Text('내보내기', style: label.copyWith(color: danger)),
                onTap: () => act(MemberAction.remove),
              ),
              Gaps.h12,
            ],
          ),
        ),
      );
    },
  );
}

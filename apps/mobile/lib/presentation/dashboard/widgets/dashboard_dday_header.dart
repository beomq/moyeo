import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/dashboard/widgets/trip_invite_sheet.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

String _memberRole(TripMember member) => switch (member.role) {
  'owner' => '여행장',
  'editor' => '메이트',
  _ => '게스트',
};

class DashboardDdayHeader extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const DashboardDdayHeader({super.key, required this.workspace});

  @override
  ConsumerState<DashboardDdayHeader> createState() =>
      _DashboardDdayHeaderState();
}

class _DashboardDdayHeaderState extends ConsumerState<DashboardDdayHeader> {
  String? get _currentUserId => ref.read(currentUserProvider)?.id;
  TripMemberAccess get _memberAccess =>
      resolveTripMemberAccess(widget.workspace, _currentUserId);
  bool get _isViewer => _memberAccess.isViewer;
  String get _treasurerId => resolveTripTreasurerId(widget.workspace);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final accent = context.primaryTint.text;

    // Members Panel Card
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: TouchArea(
        padding: AppSpacing.all20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: RichText(
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                      children: [
                        const TextSpan(text: '여행 멤버 '),
                        TextSpan(
                          text: '${widget.workspace.members.length}명',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!_isViewer) Gaps.w8,
                if (!_isViewer)
                  TouchTarget(
                    child: PressInk(
                      onTap:
                          () => showTripInviteSheet(
                            context,
                            widget.workspace.trip,
                          ),
                      decoration: BoxDecoration(
                        color: colors.infoLight,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s12,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.person_add_alt_1_outlined,
                              size: 14,
                              color: accent,
                            ),
                            Gaps.w4,
                            Text(
                              '멤버 초대',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.bold,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Gaps.h16,
            SizedBox(
              height: 104,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: widget.workspace.members.length,
                itemBuilder: (context, index) {
                  final member = widget.workspace.members[index];
                  final isTreasurer = member.id == _treasurerId;

                  final roleText = isTreasurer ? '총무' : _memberRole(member);

                  return Padding(
                    padding: const EdgeInsets.only(right: 18.0),
                    child: Column(
                      children: [
                        Stack(
                          children: [
                            AppAvatar(
                              avatarUrl: member.avatarUrl,
                              name: member.name,
                              radius: 22,
                            ),
                            if (isTreasurer)
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: colors.warning,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.wallet_rounded,
                                    size: 10,
                                    color:
                                        isDark
                                            ? colors.surface
                                            : colors.textPrimary,
                                  ),
                                ),
                              )
                            else if (member.role == 'owner')
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: const BoxDecoration(
                                    color: Colors.redAccent,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.stars_rounded,
                                    size: 10,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Gaps.h6,
                        Text(
                          member.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Gaps.h4,
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.catBackground,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            roleText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color:
                                  isDark
                                      ? colors.textSecondary
                                      : colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void showTreasurerSelectDialog(
  BuildContext context,
  TripWorkspace workspace,
  WidgetRef ref,
) {
  final colors = AppColors.of(context);
  final treasurerId = resolveTripTreasurerId(workspace);
  showDialog(
    context: context,
    useRootNavigator: true,
    builder:
        (dialogContext) => Dialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: TouchArea(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '총무 변경',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    TouchTarget(
                      child: PressInk(
                        onTap: () => Navigator.pop(dialogContext),
                        decoration: BoxDecoration(
                          color: colors.catBackground,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.close,
                            size: 16,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.4,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: workspace.members.length,
                    itemBuilder: (context, index) {
                      final member = workspace.members[index];
                      final isCurrentTreasurer = member.id == treasurerId;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color:
                              isCurrentTreasurer
                                  ? colors.primary.withAlpha(8)
                                  : colors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color:
                                isCurrentTreasurer
                                    ? colors.primary
                                    : colors.border,
                            width: isCurrentTreasurer ? 1.5 : 1,
                          ),
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            onTap: () async {
                              Navigator.pop(dialogContext);
                              await changeTreasurer(
                                context,
                                ref,
                                workspace,
                                member.id,
                              );
                            },
                            leading: AppAvatar(
                              avatarUrl: member.avatarUrl,
                              name: member.name,
                              radius: 18,
                            ),
                            title: Text(
                              member.name,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              _memberRole(member),
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.textSecondary,
                              ),
                            ),
                            trailing:
                                isCurrentTreasurer
                                    ? Icon(
                                      Icons.check_circle,
                                      color: colors.primary,
                                      size: 20,
                                    )
                                    : null,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
  );
}

Future<void> changeTreasurer(
  BuildContext context,
  WidgetRef ref,
  TripWorkspace workspace,
  String newTreasurerId,
) async {
  final result = await ref
      .read(currentUserTripWorkspaceProvider(workspace.trip.id).notifier)
      .patchTripMetadata(TripTreasurerPatch(newTreasurerId));

  result.when(
    success: (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('총무가 성공적으로 설정됐어요.')));
      }
    },
    failure: (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '총무 변경 실패: ${e.toString().replaceAll('Exception: ', '')}',
            ),
          ),
        );
      }
    },
  );
}

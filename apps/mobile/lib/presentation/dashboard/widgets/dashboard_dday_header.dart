import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../core/theme/app_borders.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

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

  Future<void> _handleInviteShare(String role) async {
    if (_currentUserId == null) return;
    try {
      final result = await ref
          .read(
            currentUserTripWorkspaceProvider(widget.workspace.trip.id).notifier,
          )
          .createTripInvite(role: role);

      await result.when<Future<void>>(
        success: (token) async {
          if (!mounted) return;
          final inviteLink = Config.tripInviteDeepLink(token);

          try {
            await Clipboard.setData(ClipboardData(text: inviteLink));
          } on PlatformException {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('초대 링크 복사에 실패했습니다. 다시 시도해 주세요.')),
            );
            return;
          }

          if (mounted) {
            showDialog(
              context: context,
              builder: (context) {
                final dialogColors = AppColors.of(context);
                return AlertDialog(
                  backgroundColor: dialogColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppDecorations.borderLarge,
                  ),
                  title: const Text('초대 링크 복사 완료 🔗'),
                  content: Text(
                    '동행 친구에게 초대 링크가 복사되었습니다.\n\n'
                    '앱 초대 링크:\n$inviteLink',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('확인'),
                    ),
                  ],
                );
              },
            );
          }
        },
        failure: (e) async => throw e,
      );
    } catch (e) {
      if (mounted) {
        final message = e.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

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
                            color: colors.primary,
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
                      onTap: () => _showInviteDialog(context),
                      decoration: BoxDecoration(
                        color:
                            isDark
                                ? const Color(0xFF14202D)
                                : const Color(0xFFEFF6FF),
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
                              color: colors.primary,
                            ),
                            Gaps.w4,
                            Text(
                              '멤버 초대',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colors.primary,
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

                  String roleText = member.role == 'owner' ? '여행장' : '메이트';
                  if (isTreasurer) {
                    roleText = '총무';
                  }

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
                                  decoration: const BoxDecoration(
                                    color: Colors.amber,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.wallet_rounded,
                                    size: 10,
                                    color: Colors.white,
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
                                      : const Color(0xFF6B7280),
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

  void _showInviteDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    String selectedRole = 'editor';
    final colors = AppColors.of(context);
    showDialog(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder: (context, setStateDialog) {
              Widget buildRoleOption({
                required String role,
                required String title,
                required String desc,
              }) {
                final isSelected = selectedRole == role;
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.s12),
                  child: PressInk(
                    onTap: () {
                      setStateDialog(() {
                        selectedRole = role;
                      });
                    },
                    decoration: BoxDecoration(
                      color:
                          isSelected
                              ? AppColors.of(
                                context,
                              ).primary.withValues(alpha: 0.08)
                              : AppColors.of(context).surface,
                      borderRadius: AppDecorations.borderLarge,
                      border: Border.all(
                        color:
                            isSelected
                                ? AppColors.of(context).primary
                                : AppColors.of(context).border,
                        width: isSelected ? AppBorders.widthThick : 1.0,
                      ),
                    ),
                    child: Padding(
                      padding: AppSpacing.all16,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color:
                                        isSelected
                                            ? colors.primary
                                            : colors.textPrimary,
                                  ),
                                ),
                                Gaps.h6,
                                Text(
                                  desc,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 11,
                                    color: colors.textSecondary,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Gaps.w12,
                          Icon(
                            isSelected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color:
                                isSelected
                                    ? colors.primary
                                    : (isDark
                                        ? Colors.grey.shade700
                                        : Colors.grey.shade300),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return Dialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                backgroundColor: colors.surface,
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s24,
                ),
                child: TouchArea(
                  padding: AppSpacing.all24,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.person_add_alt_1_rounded,
                                color: AppColors.of(context).primary,
                                size: 24,
                              ),
                              Gaps.w8,
                              Text(
                                '여행 메이트 초대',
                                style: AppTextStyles.titleMedium,
                              ),
                            ],
                          ),
                          TouchTarget(
                            child: PressInk(
                              onTap: () => Navigator.pop(dialogContext),
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.close,
                                color: colors.textSecondary,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Gaps.h8,
                      Text(
                        '초대할 링크의 권한을 선택해 주세요.',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      Gaps.h20,
                      buildRoleOption(
                        role: 'editor',
                        title: '메이트 (편집 권한)',
                        desc: '일정, 장소, 경비, 사진 추가 및 삭제 등 모든 편집 권한을 가집니다.',
                      ),
                      buildRoleOption(
                        role: 'viewer',
                        title: '게스트 (조회 권한)',
                        desc: '일정을 조회하고 사진을 볼 수 있으나, 추가/삭제 및 다운로드는 제한됩니다.',
                      ),
                      Gaps.h20,
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              style: OutlinedButton.styleFrom(
                                padding: AppSpacing.v14,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                side: BorderSide(color: colors.border),
                              ),
                              child: Text(
                                '취소',
                                style: AppTextStyles.bodySmall.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                          Gaps.w12,
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.pop(dialogContext);
                                _handleInviteShare(selectedRole);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: colors.buttonBackground,
                                foregroundColor: Colors.white,
                                padding: AppSpacing.v14,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                elevation: 0,
                              ),
                              child: Text(
                                '초대 링크 복사',
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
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
                              member.role == 'owner' ? '여행장' : '메이트',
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
        ).showSnackBar(const SnackBar(content: Text('총무가 성공적으로 설정되었습니다.')));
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

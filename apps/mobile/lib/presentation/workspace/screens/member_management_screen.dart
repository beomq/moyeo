import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/member_management_viewmodel.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class MemberManagementScreen extends ConsumerStatefulWidget {
  final String tripId;

  const MemberManagementScreen({super.key, required this.tripId});

  @override
  ConsumerState<MemberManagementScreen> createState() =>
      _MemberManagementScreenState();
}

class _MemberManagementScreenState
    extends ConsumerState<MemberManagementScreen> {
  bool _isTransferringOwnership = false;

  String _formatMemberName(String name) {
    return name.isEmpty ? '' : name.substring(0, 1);
  }

  Future<void> _confirmRemoveMember(
    BuildContext context,
    WidgetRef ref,
    String tripId,
    String userId,
    String memberName,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('멤버 내보내기'),
            content: Text('$memberName님을 여행에서 내보내시겠습니까?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('취소'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(
                  '내보내기',
                  style: TextStyle(color: AppColors.of(dialogContext).danger),
                ),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;

    final result = await ref
        .read(tripRepositoryProvider)
        .removeMember(tripId: tripId, userId: userId);

    if (!mounted) return;
    result.when(
      success: (_) {
        ref
            .read(currentUserTripWorkspaceProvider(tripId).notifier)
            .loadWorkspace(tripId);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$memberName님을 내보냈습니다.')));
      },
      failure: (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '내보내기 실패: ${e.toString().replaceAll('Exception: ', '')}',
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmTransferOwnership(
    BuildContext context,
    WidgetRef ref,
    String tripId,
    String userId,
    String memberName,
  ) async {
    if (_isTransferringOwnership) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('여행장 넘기기'),
            content: Text(
              '$memberName님에게 여행장 권한을 넘기시겠습니까?\n'
              '완료 후에는 메이트 권한으로 변경됩니다.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('취소'),
              ),
              TextButton(
                key: const Key('confirm-transfer-owner'),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('넘기기'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isTransferringOwnership = true);
    final result = await ref
        .read(tripRepositoryProvider)
        .transferTripOwnership(tripId: tripId, newOwnerId: userId);
    if (!mounted) return;
    setState(() => _isTransferringOwnership = false);

    result.when(
      success: (_) {
        ref
            .read(currentUserTripWorkspaceProvider(tripId).notifier)
            .loadWorkspace(tripId);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$memberName님에게 여행장 권한을 넘겼습니다.')),
        );
      },
      failure: (error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '여행장 변경 실패: ${error.toString().replaceAll('Exception: ', '')}',
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      currentUserTripWorkspaceProvider(widget.tripId),
    );
    final currentUserId = ref.watch(currentUserProvider)?.id;
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    final isIdentityResolved = viewer != null && viewer.userId == currentUserId;
    final colors = AppColors.of(context);

    ref.listen<MemberMutationState>(memberManagementViewModelProvider, (
      prev,
      next,
    ) {
      if (next.status == MemberMutationStatus.memberSuccess) {
        ref
            .read(currentUserTripWorkspaceProvider(widget.tripId).notifier)
            .loadWorkspace(widget.tripId);
        ref.read(memberManagementViewModelProvider.notifier).reset();
      } else if (next.status == MemberMutationStatus.memberConflict) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('권한이 이미 변경되었습니다.')));
        ref.read(memberManagementViewModelProvider.notifier).reset();
      } else if (next.status == MemberMutationStatus.memberMissing) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('멤버를 찾을 수 없습니다.')));
        ref.read(memberManagementViewModelProvider.notifier).reset();
      } else if (next.status == MemberMutationStatus.memberTerminal) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('권한 변경 실패: ${next.errorMessage ?? '알 수 없는 오류'}'),
          ),
        );
        ref.read(memberManagementViewModelProvider.notifier).reset();
      } else if (next.status == MemberMutationStatus.memberTimeout) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('권한 변경 확인 중...')));
        ref
            .read(memberManagementViewModelProvider.notifier)
            .recheckState(
              userId: next.targetUserId!,
              requestedRole: next.requestedRole!,
            );
      } else if (next.status == MemberMutationStatus.memberUncertain) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('권한 변경 결과를 확인하지 못했습니다.')));
      }
    });

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        leadingWidth: 100,
        leading: Semantics(
          label: '여행 홈',
          button: true,
          child: TextButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: Icon(
              Icons.arrow_back_ios,
              size: 14,
              color: colors.textPrimary,
            ),
            label: Text(
              '여행 홈',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
        title: Text('멤버 권한 관리', style: AppTextStyles.titleMedium),
        centerTitle: true,
      ),
      body:
          !isIdentityResolved
              ? const _ReadOnlyAuthorizationBanner()
              : workspaceState.when(
                initial: () => const Center(child: CircularProgressIndicator()),
                loading: () => const Center(child: CircularProgressIndicator()),
                success: (workspace) {
                  final viewerId = viewer.userId;
                  final isOwner = workspace.members.any(
                    (member) => member.id == viewerId && member.role == 'owner',
                  );
                  ref
                      .read(memberManagementViewModelProvider.notifier)
                      .configure(
                        repository: ref.read(tripRepositoryProvider),
                        tripId: workspace.trip.id,
                      );
                  return SingleChildScrollView(
                    padding: AppSpacing.all20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: AppSpacing.all20,
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: AppDecorations.borderXLarge,
                            border: Border.all(color: colors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '권한 안내',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                              Gaps.h12,
                              Text(
                                '여행장은 여행 멤버들의 권한을 변경할 수 있습니다.\n'
                                '* 메이트: 일정, 장소, 경비, 사진의 추가/삭제/편집이 가능합니다.\n'
                                '* 게스트: 조회만 가능하며 추가/삭제/다운로드가 불가능합니다.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                  height: 1.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Gaps.h20,
                        ListView.separated(
                          physics: const NeverScrollableScrollPhysics(),
                          shrinkWrap: true,
                          itemCount: workspace.members.length,
                          separatorBuilder: (context, index) => Gaps.h12,
                          itemBuilder: (context, index) {
                            final member = workspace.members[index];
                            final isMe = member.id == currentUserId;
                            final isMemberOwner = member.role == 'owner';
                            final memberInfo = Row(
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
                                    _formatMemberName(member.name),
                                    textAlign: TextAlign.center,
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
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        member.name + (isMe ? ' (나)' : ''),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.bodyMedium
                                            .copyWith(
                                              fontWeight: FontWeight.bold,
                                              color: colors.textPrimary,
                                            ),
                                      ),
                                      Gaps.h4,
                                      Text(
                                        isMemberOwner
                                            ? '여행장'
                                            : (member.role == 'editor'
                                                ? '메이트'
                                                : '게스트'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );

                            final memberActions =
                                isOwner && !isMe && !isMemberOwner
                                    ? Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: 124,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: AppSpacing.s2,
                                              vertical: AppSpacing.s2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.surface,
                                              borderRadius:
                                                  AppDecorations.borderMedium,
                                              border: Border.all(
                                                color: colors.border,
                                              ),
                                            ),
                                            child: CustomDropdownFormField<
                                              String
                                            >(
                                              value:
                                                  member.role == 'viewer'
                                                      ? 'viewer'
                                                      : 'editor',
                                              decoration: const InputDecoration(
                                                border: InputBorder.none,
                                                enabledBorder: InputBorder.none,
                                                focusedBorder: InputBorder.none,
                                                contentPadding: EdgeInsets.zero,
                                                filled: false,
                                              ),
                                              buttonHeight: 44,
                                              buttonPadding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: AppSpacing.s4,
                                                  ),
                                              iconSize: 16,
                                              items: const [
                                                DropdownMenuItem(
                                                  value: 'editor',
                                                  child: Text(
                                                    '메이트',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'viewer',
                                                  child: Text(
                                                    '게스트',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                              onChanged: (val) {
                                                if (val != null) {
                                                  ref
                                                      .read(
                                                        memberManagementViewModelProvider
                                                            .notifier,
                                                      )
                                                      .requestRoleChange(
                                                        userId: member.id,
                                                        role: val,
                                                        currentViewerId:
                                                            viewerId,
                                                        isTargetOwner:
                                                            isMemberOwner,
                                                      );
                                                }
                                              },
                                            ),
                                          ),
                                        ),
                                        Gaps.w8,
                                        Tooltip(
                                          message: '여행장 넘기기',
                                          child: PressInk(
                                            key: Key(
                                              'transfer-owner-${member.id}',
                                            ),
                                            onTap:
                                                _isTransferringOwnership
                                                    ? null
                                                    : () =>
                                                        _confirmTransferOwnership(
                                                          context,
                                                          ref,
                                                          workspace.trip.id,
                                                          member.id,
                                                          member.name,
                                                        ),
                                            decoration: BoxDecoration(
                                              color: colors.warningLight,
                                              borderRadius:
                                                  AppDecorations.borderMedium,
                                            ),
                                            child: Container(
                                              width: 44,
                                              height: 44,
                                              alignment: Alignment.center,
                                              child: Icon(
                                                Icons.swap_horiz,
                                                size: 18,
                                                color: colors.warning,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Gaps.w8,
                                        PressInk(
                                          onTap:
                                              () => _confirmRemoveMember(
                                                context,
                                                ref,
                                                workspace.trip.id,
                                                member.id,
                                                member.name,
                                              ),
                                          decoration: BoxDecoration(
                                            color: colors.dangerLight,
                                            borderRadius:
                                                AppDecorations.borderMedium,
                                          ),
                                          child: Container(
                                            width: 44,
                                            height: 44,
                                            alignment: Alignment.center,
                                            child: Icon(
                                              Icons.person_remove_outlined,
                                              size: 18,
                                              color: colors.danger,
                                            ),
                                          ),
                                        ),
                                      ],
                                    )
                                    : Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s12,
                                        vertical: AppSpacing.s6,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            isMemberOwner
                                                ? colors.warningLight
                                                : (member.role == 'editor'
                                                    ? colors.infoLight
                                                    : colors.catBackground),
                                        borderRadius:
                                            AppDecorations.borderSmall,
                                      ),
                                      child: Text(
                                        isMemberOwner
                                            ? '여행장'
                                            : (member.role == 'editor'
                                                ? '메이트'
                                                : '게스트'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color:
                                              isMemberOwner
                                                  ? colors.warning
                                                  : (member.role == 'editor'
                                                      ? colors.info
                                                      : colors.textSecondary),
                                        ),
                                      ),
                                    );

                            return Container(
                              padding: AppSpacing.all16,
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: colors.border),
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  if (constraints.maxWidth < 320) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        memberInfo,
                                        Gaps.h12,
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: memberActions,
                                        ),
                                      ],
                                    );
                                  }
                                  return Row(
                                    children: [
                                      Expanded(child: memberInfo),
                                      Gaps.w12,
                                      memberActions,
                                    ],
                                  );
                                },
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  );
                },
                error:
                    (msg) => Center(
                      child: Text(
                        '에러 발생: $msg',
                        style: TextStyle(color: colors.danger),
                      ),
                    ),
              ),
    );
  }
}

class _ReadOnlyAuthorizationBanner extends StatelessWidget {
  const _ReadOnlyAuthorizationBanner();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Center(
      child: Container(
        margin: AppSpacing.all20,
        padding: AppSpacing.all20,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: AppDecorations.borderXLarge,
          border: Border.all(color: colors.border),
        ),
        child: Text(
          '현재 권한을 확인하고 있습니다.',
          style: TextStyle(color: colors.textSecondary),
        ),
      ),
    );
  }
}

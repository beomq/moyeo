import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/member_management_viewmodel.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';

import '../widgets/member_actions.dart';
import '../widgets/workspace_content.dart';

class MemberManagementScreen extends ConsumerStatefulWidget {
  final String tripId;

  const MemberManagementScreen({super.key, required this.tripId});

  @override
  ConsumerState<MemberManagementScreen> createState() =>
      _MemberManagementScreenState();
}

class _MemberManagementScreenState
    extends ConsumerState<MemberManagementScreen> {
  bool _managing = false;

  bool _canManage(
    TripMember target,
    WorkspaceViewerIdentity viewer, {
    bool notifyIfStale = false,
  }) {
    if (!mounted ||
        ref.read(currentWorkspaceViewerProvider) != viewer ||
        ref.read(currentUserProvider)?.id != viewer.userId ||
        ref.read(memberManagementViewModelProvider).status.isBusy) {
      return false;
    }
    final members = ref
        .read(currentUserTripWorkspaceProvider(widget.tripId))
        .whenOrNull(success: (workspace) => workspace.members);
    final eligible =
        members != null &&
        members.any((m) => m.id == viewer.userId && m.role == 'owner') &&
        members.any(
          (m) =>
              m.id == target.id &&
              m.name == target.name &&
              m.role == target.role &&
              m.role != 'owner',
        );
    if (!eligible && notifyIfStale) _showMemberChanged();
    return eligible;
  }

  void _showMemberChanged() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('멤버 정보가 바뀌었어요. 다시 확인해 주세요.')),
    );
  }

  Future<void> _manage(
    TripMember member,
    WorkspaceViewerIdentity viewer,
  ) async {
    if (_managing || !_canManage(member, viewer)) return;
    _managing = true;
    try {
      final action = await chooseMemberAction(context, member);
      if (action == null || !mounted) return;
      if (!_canManage(member, viewer, notifyIfStale: true)) return;
      switch (action) {
        case MemberAction.editor || MemberAction.viewer:
          if (member.role == action.name) return;
          ref
              .read(memberManagementViewModelProvider.notifier)
              .requestRoleChange(
                userId: member.id,
                role: action.name,
                currentViewerId: viewer.userId,
                isTargetOwner: member.role == 'owner',
              );
        case MemberAction.transfer || MemberAction.remove:
          final transfer = action == MemberAction.transfer;
          final name = member.name;
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialog) {
              void finish(bool value) {
                if (ModalRoute.of(dialog)?.isCurrent == true) {
                  Navigator.pop(dialog, value);
                }
              }

              return AlertDialog(
                scrollable: true,
                title: Text(transfer ? '여행장 넘기기' : '멤버 내보내기'),
                content: Text(
                  transfer
                      ? '$name 님에게 여행장을 넘길까요?\n넘기면 나는 메이트가 돼요.'
                      : '$name 님을 여행에서 내보낼까요?',
                ),
                actions: [
                  TextButton(
                    onPressed: () => finish(false),
                    child: const Text('취소'),
                  ),
                  TextButton(
                    key: transfer ? const Key('confirm-transfer-owner') : null,
                    onPressed: () => finish(true),
                    child:
                        transfer
                            ? const Text('넘기기')
                            : Text(
                              '내보내기',
                              style: TextStyle(
                                color: AppColors.of(dialog).danger,
                              ),
                            ),
                  ),
                ],
              );
            },
          );
          if (confirmed != true || !mounted) return;
          if (!_canManage(member, viewer)) {
            _showMemberChanged();
            return;
          }
          final repo = ref.read(tripRepositoryProvider);
          final tripId = widget.tripId;
          final result =
              transfer
                  ? await repo.transferTripOwnership(
                    tripId: tripId,
                    newOwnerId: member.id,
                  )
                  : await repo.removeMember(tripId: tripId, userId: member.id);
          if (!mounted || ref.read(currentWorkspaceViewerProvider) != viewer) {
            return;
          }
          final message = result.when(
            success: (_) {
              ref
                  .read(currentUserTripWorkspaceProvider(tripId).notifier)
                  .loadWorkspace(tripId);
              return transfer ? '$name 님에게 여행장을 넘겼어요.' : '$name 님을 내보냈어요.';
            },
            failure: (error) {
              if (error == TripRemovalFailure.unknown) {
                // 답만 끊겨 이미 바뀌었을 수 있으니 목록을 다시 읽어 보여 준다.
                ref
                    .read(currentUserTripWorkspaceProvider(tripId).notifier)
                    .refreshSections({WorkspaceSection.members});
                return '${transfer ? '여행장을 넘겼는지' : '$name 님을 내보냈는지'} 확인하지 못했어요. 멤버 목록을 확인해 주세요.';
              }
              return '${transfer ? '여행장을 넘기지 못했어요.' : '내보내지 못했어요.'} ${error.toString().replaceAll('Exception: ', '')}';
            },
          );
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      _managing = false;
    }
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
        ).showSnackBar(const SnackBar(content: Text('권한이 이미 변경됐어요.')));
        ref.read(memberManagementViewModelProvider.notifier).reset();
      } else if (next.status == MemberMutationStatus.memberMissing) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('멤버를 찾을 수 없어요.')));
        ref.read(memberManagementViewModelProvider.notifier).reset();
      } else if (next.status == MemberMutationStatus.memberTerminal) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('권한을 바꾸지 못했어요. 잠시 후 다시 시도해 주세요.')),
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
        ).showSnackBar(const SnackBar(content: Text('권한 변경 결과를 확인하지 못했어요.')));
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
      body: WorkspaceContent(
        child:
            !isIdentityResolved
                ? const _ReadOnlyAuthorizationBanner()
                : workspaceState.when(
                  initial:
                      () => const Center(child: CircularProgressIndicator()),
                  loading:
                      () => const Center(child: CircularProgressIndicator()),
                  success: (workspace) {
                    final viewerId = viewer.userId;
                    final isOwner = workspace.members.any(
                      (member) =>
                          member.id == viewerId && member.role == 'owner',
                    );
                    ref
                        .read(memberManagementViewModelProvider.notifier)
                        .configure(
                          repository: ref.read(tripRepositoryProvider),
                          tripId: workspace.trip.id,
                        );
                    return SingleChildScrollView(
                      padding: AppSpacing.all20.add(
                        EdgeInsets.only(
                          bottom: MediaQuery.paddingOf(context).bottom,
                        ),
                      ),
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
                                  '역할 안내',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textPrimary,
                                  ),
                                ),
                                Gaps.h12,
                                Text(
                                  '메이트는 일정, 장소, 경비, 사진을 넣고 고치고 지워요.\n'
                                  '게스트는 보기만 하고 내려받을 수 없어요.'
                                  '${!isOwner
                                      ? '\n역할은 여행장만 바꿀 수 있어요.'
                                      : workspace.members.length > 1
                                      ? '\n역할을 바꾸면 바로 적용돼요.'
                                      : ''}',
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
                              final canManage =
                                  isOwner && !isMe && member.role != 'owner';
                              return MemberRow(
                                member: member,
                                isMe: isMe,
                                onManage:
                                    canManage
                                        ? () => _manage(member, viewer)
                                        : null,
                              );
                            },
                          ),
                        ],
                      ),
                    );
                  },
                  error:
                      (_) => Center(
                        child: Text(
                          '멤버 정보를 불러오지 못했어요.\n뒤로 갔다가 다시 열어 주세요.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.danger),
                        ),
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
          '현재 권한을 확인하고 있어요.',
          style: TextStyle(color: colors.textSecondary),
        ),
      ),
    );
  }
}

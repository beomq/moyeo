import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/avatar_helper.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';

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
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .createTripInvite(role: role);

      result.when(
        success: (token) async {
          final inviteLink = Config.tripInviteDeepLink(token);
          final webInviteLink = Config.tripInviteWebUrl(token);

          await Clipboard.setData(ClipboardData(text: webInviteLink));

          if (mounted) {
            showDialog(
              context: context,
              builder:
                  (context) => AlertDialog(
                    title: const Text('초대 링크 복사 완료 🔗'),
                    content: Text(
                      '동행 친구에게 초대 링크가 복사되었습니다.\n\n'
                      '웹 링크:\n$webInviteLink\n\n'
                      '앱 딥링크:\n$inviteLink',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('확인'),
                      ),
                    ],
                  ),
            );
          }
        },
        failure: (e) {
          throw e;
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '초대 링크 생성 실패: ${e.toString().replaceAll('Exception: ', '')}',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    // Members Panel Card
    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              RichText(
                text: TextSpan(
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.of(context).textPrimary,
                  ),
                  children: [
                    const TextSpan(text: '여행 멤버 '),
                    TextSpan(
                      text: '${widget.workspace.members.length}명',
                      style: TextStyle(color: AppColors.of(context).primary),
                    ),
                  ],
                ),
              ),
              if (!_isViewer)
                GestureDetector(
                  onTap: () => _showInviteDialog(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF14202D)
                              : const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.person_add_alt_1_outlined,
                          size: 14,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '멤버 초대',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 90,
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
                          member.avatarUrl != null &&
                                  getAvatarUrl(member.avatarUrl!).isNotEmpty
                              ? CircleAvatar(
                                radius: 22,
                                backgroundImage: NetworkImage(
                                  getAvatarUrl(member.avatarUrl!),
                                ),
                              )
                              : CircleAvatar(
                                radius: 22,
                                backgroundColor: AppColors.of(
                                  context,
                                ).primary.withAlpha(20),
                                child: Text(
                                  member.name.isNotEmpty
                                      ? member.name.substring(0, 1)
                                      : 'M',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.of(context).primary,
                                  ),
                                ),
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
                      const SizedBox(height: 6),
                      Text(
                        member.name,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.of(context).textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color:
                              isDark
                                  ? const Color(0xFF1E1E24)
                                  : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          roleText,
                          style: TextStyle(
                            fontSize: 9,
                            color:
                                isDark
                                    ? colors.textSecondary
                                    : const Color(0xFF6B7280),
                            fontWeight: FontWeight.bold,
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
    );
  }

  void _showInviteDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    String selectedRole = 'editor';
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
                return GestureDetector(
                  onTap: () {
                    setStateDialog(() {
                      selectedRole = role;
                    });
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color:
                          isSelected
                              ? AppColors.of(
                                context,
                              ).primary.withValues(alpha: 0.08)
                              : AppColors.of(context).surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color:
                            isSelected
                                ? AppColors.of(context).primary
                                : AppColors.of(context).border,
                        width: isSelected ? 2.0 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color:
                                      isSelected
                                          ? AppColors.of(context).primary
                                          : AppColors.of(context).textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                desc,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.of(context).textSecondary,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Icon(
                          isSelected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color:
                              isSelected
                                  ? AppColors.of(context).primary
                                  : (isDark
                                      ? Colors.grey.shade700
                                      : Colors.grey.shade300),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return Dialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                backgroundColor:
                    isDark ? const Color(0xFF161619) : Colors.white,
                insetPadding: const EdgeInsets.symmetric(horizontal: 24),
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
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
                              SizedBox(width: 8),
                              Text(
                                '여행 메이트 초대',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.of(context).textPrimary,
                                ),
                              ),
                            ],
                          ),
                          GestureDetector(
                            onTap: () => Navigator.pop(dialogContext),
                            child: Icon(
                              Icons.close,
                              color: AppColors.of(context).textSecondary,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '초대할 링크의 권한을 선택해 주세요.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.of(context).textSecondary,
                        ),
                      ),
                      const SizedBox(height: 20),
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
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                side: BorderSide(color: Colors.grey.shade300),
                              ),
                              child: Text(
                                '취소',
                                style: TextStyle(
                                  color: AppColors.of(context).textSecondary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.pop(dialogContext);
                                _handleInviteShare(selectedRole);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.of(context).primary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                elevation: 0,
                              ),
                              child: const Text(
                                '초대 링크 복사',
                                style: TextStyle(fontWeight: FontWeight.bold),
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
          child: Padding(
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
                        fontWeight: FontWeight.w900,
                        color: colors.textPrimary,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.pop(dialogContext),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: colors.catBackground,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close,
                          size: 16,
                          color: colors.textSecondary,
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
                          leading: CircleAvatar(
                            radius: 18,
                            backgroundColor: colors.primary.withAlpha(20),
                            backgroundImage:
                                member.avatarUrl != null &&
                                        getAvatarUrl(
                                          member.avatarUrl!,
                                        ).isNotEmpty
                                    ? NetworkImage(
                                      getAvatarUrl(member.avatarUrl!),
                                    )
                                    : null,
                            child:
                                member.avatarUrl == null ||
                                        getAvatarUrl(member.avatarUrl!).isEmpty
                                    ? Text(
                                      member.name.isNotEmpty
                                          ? member.name.substring(0, 1)
                                          : 'M',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: colors.primary,
                                      ),
                                    )
                                    : null,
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
      .read(tripWorkspaceViewModelProvider(workspace.trip.id).notifier)
      .updateTreasurer(
        newTreasurerId: newTreasurerId,
        currentDescription: workspace.trip.description,
      );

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

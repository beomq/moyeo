import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/data/providers/auth_provider.dart';

class MemberManagementScreen extends ConsumerStatefulWidget {
  final String tripId;
  final bool isOwner;

  const MemberManagementScreen({
    super.key,
    required this.tripId,
    required this.isOwner,
  });

  @override
  ConsumerState<MemberManagementScreen> createState() =>
      _MemberManagementScreenState();
}

class _MemberManagementScreenState
    extends ConsumerState<MemberManagementScreen> {
  String _formatMemberName(String name) {
    if (name.isEmpty) return '';
    if (name.length == 2) {
      return '${name[0]}\n${name[1]}';
    } else if (name.length == 3) {
      return '${name[0]}${name[1]}\n${name[2]}';
    } else if (name.length > 3) {
      return '${name.substring(0, name.length - 1)}\n${name[name.length - 1]}';
    }
    return name;
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );
    final currentUserId = ref.watch(currentUserProvider)?.id;
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        leadingWidth: 100,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: AppSpacing.s16),
            child: Row(
              children: [
                Icon(Icons.arrow_back_ios, size: 14, color: colors.textPrimary),
                Gaps.w4,
                Text(
                  '대시보드',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
        title: Text(
          '멤버 관리',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: colors.textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: workspaceState.when(
        initial: () => const Center(child: CircularProgressIndicator()),
        loading: () => const Center(child: CircularProgressIndicator()),
        success:
            (workspace) => SingleChildScrollView(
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
                          '멤버 권한 설정',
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

                      return Container(
                        padding: AppSpacing.all16,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: colors.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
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
                                Gaps.w16,
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      member.name + (isMe ? ' (나)' : ''),
                                      style: TextStyle(
                                        fontSize: 15,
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
                              ],
                            ),
                            if (widget.isOwner && !isMe && !isMemberOwner)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s4,
                                  vertical: AppSpacing.s2,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: AppDecorations.borderMedium,
                                  border: Border.all(color: colors.border),
                                ),
                                child: CustomDropdownFormField<String>(
                                  value:
                                      member.role == 'owner'
                                          ? 'editor'
                                          : member.role,
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                    filled: false,
                                  ),
                                  buttonHeight: 34,
                                  buttonPadding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.s8,
                                  ),
                                  iconSize: 18,
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'editor',
                                      child: Text(
                                        '메이트',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'viewer',
                                      child: Text(
                                        '게스트',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                    ),
                                  ],
                                  onChanged: (val) async {
                                    if (val != null) {
                                      final result = await ref
                                          .read(
                                            tripWorkspaceViewModelProvider(
                                              workspace.trip.id,
                                            ).notifier,
                                          )
                                          .updateMemberRole(
                                            userId: member.id,
                                            role: val,
                                          );

                                      result.when(
                                        success: (_) {},
                                        failure: (e) {
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  '권한 변경 실패: ${e.toString().replaceAll('Exception: ', '')}',
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                      );
                                    }
                                  },
                                ),
                              )
                              else
                                Container(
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
                                    borderRadius: AppDecorations.borderSmall,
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
                                ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
        error:
            (msg) => Center(
              child: Text(
                '에러 발생: $msg',
                style: const TextStyle(color: Colors.red),
              ),
            ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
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

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      appBar: AppBar(
        backgroundColor: AppColors.of(context).background,
        elevation: 0,
        leadingWidth: 100,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                Icon(
                  Icons.arrow_back_ios,
                  size: 14,
                  color: AppColors.textPrimary,
                ),
                const SizedBox(width: 4),
                Text(
                  '대시보드',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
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
            color: AppColors.textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: workspaceState.when(
        initial: () => const Center(child: CircularProgressIndicator()),
        loading: () => const Center(child: CircularProgressIndicator()),
        success:
            (workspace) => SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20.0),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '멤버 권한 설정',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '여행장은 여행 멤버들의 권한을 변경할 수 있습니다.\n'
                          '* 메이트: 일정, 장소, 경비, 사진의 추가/삭제/편집이 가능합니다.\n'
                          '* 게스트: 조회만 가능하며 추가/삭제/다운로드가 불가능합니다.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  ListView.separated(
                    physics: const NeverScrollableScrollPhysics(),
                    shrinkWrap: true,
                    itemCount: workspace.members.length,
                    separatorBuilder:
                        (context, index) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final member = workspace.members[index];
                      final isMe = member.id == currentUserId;
                      final isMemberOwner = member.role == 'owner';

                      return Container(
                        padding: const EdgeInsets.all(16.0),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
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
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    _formatMemberName(member.name),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      member.name + (isMe ? ' (나)' : ''),
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isMemberOwner
                                          ? '여행장'
                                          : (member.role == 'editor'
                                              ? '메이트'
                                              : '게스트'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            if (widget.isOwner && !isMe && !isMemberOwner)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: DropdownButton<String>(
                                  value:
                                      member.role == 'owner'
                                          ? 'editor'
                                          : member.role,
                                  underline: const SizedBox(),
                                  icon: Icon(
                                    Icons.keyboard_arrow_down,
                                    color: AppColors.textSecondary,
                                    size: 18,
                                  ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textPrimary,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'editor',
                                      child: Text('메이트'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'viewer',
                                      child: Text('게스트'),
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
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      isMemberOwner
                                          ? const Color(0xFFFEF3C7)
                                          : (member.role == 'editor'
                                              ? const Color(0xFFEFF6FF)
                                              : const Color(0xFFF1F5F9)),
                                  borderRadius: BorderRadius.circular(8),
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
                                            ? const Color(0xFFD97706)
                                            : (member.role == 'editor'
                                                ? const Color(0xFF2563EB)
                                                : const Color(0xFF475569)),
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

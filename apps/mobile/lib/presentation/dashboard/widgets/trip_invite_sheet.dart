import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/trip_period.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/dashboard/widgets/trip_invite_share.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

Future<void> showTripInviteSheet(BuildContext context, Trip trip) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      builder: (_) => _InviteSheet(trip: trip),
    );

/// 멤버 초대: 권한은 한 줄로 고르고, 보내기를 누르면 공유 창이 열린다.
class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet({required this.trip});

  final Trip trip;

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  String _role = 'editor';
  bool _busy = false;
  String? _problem;

  /// 이 창에서 만든 링크. 다시 눌러도 새로 만들지 않아 쓰지 않는 초대가 남지 않는다.
  final _tokens = <String, String>{};

  Future<void> _send({bool copy = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin =
        box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    final role = _role;
    final token = _tokens[role] ?? await _create(role);
    if (!mounted) return;
    final result =
        token == null
            ? null
            : copy
            ? await copyTripInvite(token)
            : await shareTripInvite(widget.trip, token, origin: origin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = switch (result) {
        null => '초대 링크를 만들지 못했어요. 다시 시도해 주세요.',
        InviteSend.failed when copy => '링크를 복사하지 못했어요. 다시 시도해 주세요.',
        InviteSend.failed => '공유 창을 열지 못했어요. 링크를 복사해 보내 주세요.',
        InviteSend.sent || InviteSend.closed => null,
      };
    });
    if (result != InviteSend.sent) return;
    Navigator.of(context).pop();
    if (copy) {
      messenger.showSnackBar(const SnackBar(content: Text('초대 링크를 복사했어요.')));
    }
  }

  Future<String?> _create(String role) async {
    final result = await ref
        .read(currentUserTripWorkspaceProvider(widget.trip.id).notifier)
        .createTripInvite(role: role);
    return result.when(
      success: (token) => _tokens[role] = token,
      failure: (_) => null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final trip = widget.trip;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '멤버 초대하기',
                    style: AppTextStyles.titleLarge.copyWith(
                      fontSize: 22,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '닫기',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, color: colors.textSecondary),
                ),
              ],
            ),
            Gaps.h4,
            Text(
              '${trip.title} · ${TripPeriod(trip.startDate, trip.endDate).label(year: false)}',
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
            Gaps.h20,
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  for (final (role, label) in const [
                    ('editor', '같이 고치기'),
                    ('viewer', '보기만'),
                  ])
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: _role == role,
                        child: PressInk(
                          onTap: () => setState(() => _role = role),
                          decoration: BoxDecoration(
                            color: _role == role ? colors.surface : null,
                            borderRadius: AppDecorations.borderMedium,
                          ),
                          child: SizedBox(
                            height: 44,
                            child: Center(
                              child: Text(
                                label,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight:
                                      _role == role
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                  color:
                                      _role == role
                                          ? context.primaryTint.text
                                          : colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Gaps.h8,
            Text(
              _role == 'editor'
                  ? '메이트로 들어와요. 일정, 경비, 사진을 함께 넣고 고칠 수 있어요.'
                  : '게스트로 들어와요. 일정과 사진을 볼 수만 있고 내려받을 수는 없어요.',
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
            Gaps.h24,
            if (_problem case final problem?) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  problem,
                  style: AppTextStyles.bodySmall.copyWith(color: colors.danger),
                ),
              ),
              Gaps.h8,
            ],
            CustomButton(
              text: '초대 링크 보내기',
              icon: Icons.ios_share,
              isLoading: _busy,
              onPressed: _send,
            ),
            Gaps.h8,
            CustomButton.outlined(
              text: '링크만 복사',
              enabled: !_busy,
              onPressed: () => _send(copy: true),
            ),
            Gaps.h12,
            Text(
              '한 링크로 7일 동안 10명까지 들어올 수 있어요.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(
                fontSize: 13,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

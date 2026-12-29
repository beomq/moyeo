import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_cover_cache.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_text_extent.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';
import 'package:moyeo/presentation/common_widgets/place_photo_image.dart';
import 'package:moyeo/presentation/workspace/screens/member_management_screen.dart';
import 'package:moyeo/core/theme/press_mark.dart';

/// 헤더 블러를 제거하는 스크롤 비율 임계값.
/// 이 값 이상 접히면 BackdropFilter 블러를 끄고 정적 그라데이션만 유지한다.
const double kHeaderBlurCollapseThreshold = 0.6;

/// 상단 버튼 줄의 위 여백, 버튼 하나의 최소 높이(뒤로가기는 한 변), 탭바 칸의
/// 최소 높이. 글자가 커지면 실제 높이는 내용에 맞춰 이 값에서 늘어난다.
const double _headerActionTop = AppSpacing.s12;
const double _headerActionHeight = 48.0;
const double _headerTabBarHeight = 44.0;

const String _memberActionLabel = '멤버 권한 관리';
const String _manageActionLabel = '여행 관리';
const String _leaveActionLabel = '여행 나가기';

class WorkspaceSliverHeader extends ConsumerStatefulWidget {
  final TripWorkspace workspace;
  final String dDayText;
  final ScrollController scrollController;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;

  const WorkspaceSliverHeader({
    super.key,
    required this.workspace,
    required this.dDayText,
    required this.scrollController,
    required this.selectedIndex,
    required this.onTabSelected,
  });

  @override
  ConsumerState<WorkspaceSliverHeader> createState() =>
      _WorkspaceSliverHeaderState();
}

class _WorkspaceSliverHeaderState extends ConsumerState<WorkspaceSliverHeader> {
  late final ValueNotifier<double> _scrollNotifier;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _retryNotice;

  @override
  void initState() {
    super.initState();
    _scrollNotifier = ValueNotifier<double>(_currentOffset);
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant WorkspaceSliverHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
      _onScroll();
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    _scrollNotifier.dispose();
    super.dispose();
  }

  double get _currentOffset =>
      widget.scrollController.hasClients ? widget.scrollController.offset : 0.0;

  void _onScroll() {
    if (!mounted) return;
    _scrollNotifier.value = _currentOffset;
  }

  void _showRetryNotice(String tripId, WorkspaceViewerIdentity viewer) {
    if (_retryNotice != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final status = workspaceReadStatusProvider(tripId);
    // 화면 전환 중 같은 안내가 양쪽 Scaffold에 그려져도 다음 안내는 지우지 않는다.
    var removed = false;
    final notice = messenger.showSnackBar(
      SnackBar(
        // 다른 안내 뒤에 대기하다가 재조회가 끝난 뒤에야 표시될 수도 있다.
        content: Consumer(
          builder: (noticeContext, noticeRef, _) {
            if (mounted &&
                widget.workspace.trip.id == tripId &&
                noticeRef.watch(currentWorkspaceViewerProvider) == viewer &&
                noticeRef.watch(status).savedButRefreshFailed) {
              return const Text('저장은 완료되었지만 새 정보를 불러오지 못했습니다.');
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!removed && noticeContext.mounted && messenger.mounted) {
                removed = true;
                messenger.removeCurrentSnackBar();
              }
            });
            return const SizedBox.shrink();
          },
        ),
        action: SnackBarAction(
          label: '다시 조회',
          onPressed: () {
            // 이 동작은 현재 안내를 닫는다. 다시 실패하면 새 안내를 허용한다.
            removed = true;
            _retryNotice = null;
            if (mounted &&
                widget.workspace.trip.id == tripId &&
                ref.read(currentWorkspaceViewerProvider) == viewer &&
                ref.read(status).savedButRefreshFailed) {
              ref
                  .read(currentUserTripWorkspaceProvider(tripId).notifier)
                  .retryFailedReads();
            }
          },
        ),
      ),
    );
    _retryNotice = notice;
    notice.closed.then((_) {
      if (_retryNotice == notice) _retryNotice = null;
    });
  }

  bool _canManageTrip(String? id) {
    if (id == null) return false;
    final member =
        widget.workspace.members.reversed.where((m) => m.id == id).firstOrNull;
    return member?.role == 'owner' || member?.role == 'editor';
  }

  void _openManagement() {
    if (!mounted) return;
    final viewer = ref.read(currentWorkspaceViewerProvider);
    final id = ref.read(currentUserProvider)?.id;
    showWorkspaceSettingsDialog(
      context,
      ref,
      widget.workspace,
      viewer?.userId == id && _canManageTrip(id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    final tripId = widget.workspace.trip.id;
    ref.listen(workspaceReadStatusProvider(tripId), (previous, next) {
      if (!next.savedButRefreshFailed || viewer == null) return;
      _showRetryNotice(tripId, viewer);
    });
    final currentUserId = ref.watch(currentUserProvider)?.id;
    final isIdentityResolved = viewer != null && viewer.userId == currentUserId;
    final canManageTrip = isIdentityResolved && _canManageTrip(currentUserId);

    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final safe = MediaQuery.paddingOf(context);
        final metrics = AdaptiveLayout.fromWidth(
          constraints.crossAxisExtent - safe.horizontal,
        );
        final contentWidth = math.min(
          metrics.width,
          AdaptiveLayout.of(context).contentMaxWidth,
        );
        final gutter = (metrics.width - contentWidth) / 2;
        final trip = widget.workspace.trip;
        final String tripDates = '${trip.startDate} — ${trip.endDate}';
        final double horizontalInset =
            metrics.isCompact ? AppSpacing.s16 : metrics.horizontalPadding;

        // 헤더의 높이는 고정값이 아니라 지금 글자 배율로 잰 내용에서 나온다.
        // 글자가 커지면 탭바·버튼 줄·정보 블록이 차지하는 만큼 헤더가 자라고,
        // 기본 배율에서는 디자인 높이(220/240)가 그대로 남는다.
        final double tabBarHeight = math.max(
          _headerTabBarHeight,
          WorkspaceTabBar.heightFor(context, contentWidth),
        );
        final List<Size> labelledActions = [
          if (isIdentityResolved)
            for (final label in [
              _memberActionLabel,
              canManageTrip ? _manageActionLabel : _leaveActionLabel,
            ])
              _HeaderActionButton.labelledSize(context, label),
        ];
        final double actionHeight = labelledActions.fold(
          _headerActionHeight,
          (height, action) => math.max(height, action.height),
        );
        // 좁은 폭에서는 멤버 관리를 이름이 있는 아이콘으로 남긴다.
        final available = contentWidth - 2 * horizontalInset;
        final labelsWidth = labelledActions.fold<double>(
          _headerActionHeight,
          (width, action) => width + AppSpacing.s8 + action.width,
        );
        final compactMember = labelsWidth > available;
        final stackActions =
            compactMember &&
            labelledActions.isNotEmpty &&
            2 * (_headerActionHeight + AppSpacing.s8) +
                    labelledActions.last.width >
                available;
        final int actionRows = stackActions ? labelledActions.length : 1;
        final double toolbarHeight =
            _headerActionTop +
            actionRows * actionHeight +
            (actionRows - 1) * AppSpacing.s8;

        final double contentBottom = tabBarHeight + AppSpacing.s4;
        // 어느 폭에서도 제목과 같은 시작선에 배지를 놓고 버튼 행은 피한다.
        final double infoTop = toolbarHeight + AppSpacing.s8;
        final double expandedHeight = math.max(
          metrics.isCompact ? 220.0 : 240.0,
          infoTop +
              _TripInfoBlock.heightOf(
                context,
                status: widget.dDayText,
                title: trip.title,
                dates: tripDates,
              ) +
              contentBottom,
        );
        final double infoHeight = expandedHeight - contentBottom - infoTop;

        return ValueListenableBuilder<double>(
          valueListenable: _scrollNotifier,
          builder: (context, scrollOffset, child) {
            final colors = AppColors.of(context);
            String coverUrl = "";
            String coverRef = "";
            Map<String, dynamic> descMap = {};
            try {
              if (trip.description.startsWith("{")) {
                descMap = jsonDecode(trip.description);
                final path = descMap['coverImageUrl'] ?? "";
                if (path.isNotEmpty) {
                  if (path.startsWith('/api/places/photo')) {
                    // 서명이 필요한 Google Places 사진: PlacePhotoImage가 교환한다.
                    coverRef = path;
                  } else {
                    coverUrl = path;
                  }
                }
              }
            } catch (_) {}

            final String country = descMap['country'] ?? '';
            final String city = descMap['city'] ?? '';
            // 상태를 알 수 없으면 배지와 구분점을 함께 뺀다.
            final String statusSuffix =
                widget.dDayText.isEmpty ? '' : ' • ${widget.dDayText}';

            final double statusBarHeight = MediaQuery.of(context).padding.top;
            final double collapsedTitleInset =
                horizontalInset + _headerActionHeight + AppSpacing.s8;
            final double collapsedTitleRightInset =
                isIdentityResolved
                    ? horizontalInset +
                        AppSpacing.s16 +
                        labelledActions.last.width +
                        (compactMember
                            ? _headerActionHeight
                            : labelledActions.first.width)
                    : collapsedTitleInset;

            // 스크롤 오프셋을 기반으로 비율을 직접 도출합니다.
            final double collapseDistance = expandedHeight - toolbarHeight;
            final double scrollRatio = (scrollOffset / collapseDistance).clamp(
              0.0,
              1.0,
            );

            // 스크롤 높이 상태바 포함 여부 동적 체크
            final bool hasStatusBar = statusBarHeight > 0.0;
            final double actualStatusBarHeight =
                hasStatusBar ? statusBarHeight : 0.0;

            // 이미지는 스크롤이 60% 이상 진행되면 완전히 사라지게 합니다.
            final double imageOpacity = (1.0 - (scrollRatio / 0.6)).clamp(
              0.0,
              1.0,
            );

            return SliverAppBar(
              pinned: true,
              expandedHeight: expandedHeight,
              toolbarHeight: toolbarHeight,
              elevation: 0.0,
              backgroundColor: Colors.transparent,
              automaticallyImplyLeading: false,
              flexibleSpace: Stack(
                fit: StackFit.expand,
                children: [
                  // 기본 배경 - 프리미엄 다크 네이비 그라데이션 (접혔을 때 85% 투명도를 줘서 뒤쪽 콘텐츠가 뽀얗게 비치도록 유도)
                  Opacity(
                    opacity: 1.0 - (scrollRatio * 0.15),
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0xFF0F172A),
                            Color(0xFF1E293B),
                          ], // Slate-Indigo 계열의 프리미엄 다크 모드 톤
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                    ),
                  ),
                  // 커버 이미지 레이어 (스크롤 비율에 따라 페이드아웃, 로컬 file:// 대응)
                  if (coverRef.isNotEmpty)
                    Opacity(
                      opacity: imageOpacity,
                      child: PlacePhotoImage(
                        coverImage: coverRef,
                        width: constraints.crossAxisExtent,
                        height: expandedHeight,
                        fit: BoxFit.cover,
                        fallback: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFF1E3A8A), Color(0xFF3B82F6)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (coverUrl.isNotEmpty)
                    Opacity(
                      opacity: imageOpacity,
                      child: TripCoverImage(
                        tripId: trip.id,
                        imageUrl: coverUrl,
                        width: constraints.crossAxisExtent,
                        height: expandedHeight,
                        fit: BoxFit.cover,
                        errorWidget: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFF1E3A8A), Color(0xFF3B82F6)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Opacity(
                      opacity: imageOpacity,
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0xFF1E3A8A),
                              Color(0xFF3B82F6),
                            ], // 기본 블루 계열 그라데이션
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                      ),
                    ),
                  // 어두운 그라데이션 오버레이 필터
                  // 펼쳐졌을 때는 가독성을 챙기고, 접혔을 때는 불필요한 과도한 어둠 대신 자연스러운 베일만 유지
                  Opacity(
                    opacity: 1.0 - (scrollRatio * 0.3),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.black.withValues(alpha: 0.35),
                            Colors.black.withValues(alpha: 0.65),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                  // 글래스모피즘 블러 효과 (임계값 미만에서만 동작, 이상에서는 정적 그라데이션으로 전환)
                  if (scrollRatio > 0.0 &&
                      scrollRatio < kHeaderBlurCollapseThreshold)
                    ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: scrollRatio * 16.0,
                          sigmaY: scrollRatio * 16.0,
                        ),
                        child: Container(
                          color: const Color(0xFF0F172A).withValues(
                            alpha: scrollRatio * 0.35,
                          ), // 접힐수록 다크 네이비 틴트를 한 겹 더 입혀 깊이감 형성
                        ),
                      ),
                    ),
                  // SliverAppBar의 bottom은 이미 가로 안전 여백을 소비한다.
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: tabBarHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.background,
                        border: Border(
                          bottom: BorderSide(
                            color: colors.border,
                            width: WorkspaceTabBar.dividerWidth,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 아래 영역: 사진과 함께 정보 (D-Day 배지, 여행 타이틀, 날짜) - 스크롤에 따라 페이드아웃 (35% 시점에 조기 페이드아웃)
                  Positioned(
                    bottom: contentBottom,
                    left: safe.left + gutter + horizontalInset,
                    right: safe.right + gutter + horizontalInset,
                    height: infoHeight,
                    child: Opacity(
                      opacity: (1.0 - (scrollRatio / 0.35)).clamp(0.0, 1.0),
                      child: _TripInfoBlock(
                        status: widget.dDayText,
                        title: trip.title,
                        dates: tripDates,
                      ),
                    ),
                  ),
                  // 상단 컨트롤 바 영역: 뒤로가기 및 우측 설정/권한/수정 버튼들 배치 (Y축 상태바 아래에 정밀 정렬)
                  Positioned(
                    top: actualStatusBarHeight + _headerActionTop,
                    left: safe.left + gutter + horizontalInset,
                    right: safe.right + gutter + horizontalInset,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _HeaderActionButton(
                          label: '뒤로가기',
                          icon: Icons.arrow_back_ios_new_rounded,
                          showLabel: false,
                          onPressed: () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Flex(
                              direction:
                                  stackActions
                                      ? Axis.vertical
                                      : Axis.horizontal,
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment:
                                  stackActions
                                      ? CrossAxisAlignment.end
                                      : CrossAxisAlignment.center,
                              spacing: AppSpacing.s8,
                              children: [
                                if (isIdentityResolved) ...[
                                  _HeaderActionButton(
                                    label: _memberActionLabel,
                                    showLabel: !compactMember,
                                    icon: Icons.manage_accounts_outlined,
                                    onPressed:
                                        () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder:
                                                (context) =>
                                                    MemberManagementScreen(
                                                      tripId:
                                                          widget
                                                              .workspace
                                                              .trip
                                                              .id,
                                                    ),
                                          ),
                                        ),
                                  ),
                                  if (canManageTrip)
                                    _HeaderActionButton(
                                      label: _manageActionLabel,
                                      icon: Icons.edit_outlined,
                                      onPressed: _openManagement,
                                    )
                                  else
                                    _HeaderActionButton(
                                      label: _leaveActionLabel,
                                      icon: Icons.exit_to_app,
                                      isDestructive: true,
                                      onPressed:
                                          () => leaveTripWorkspace(
                                            context,
                                            ref,
                                            widget.workspace.trip.id,
                                          ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 접혔을 때 상단 고급 매거진풍 타이틀 (2줄 서브메타+메인 레이어 구조, 스무스 페이드인 - 65% 이상에서 페이드인 시작)
                  Positioned(
                    top: actualStatusBarHeight,
                    left: safe.left + gutter + collapsedTitleInset,
                    right: safe.right + gutter + collapsedTitleRightInset,
                    height: kToolbarHeight,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: ((scrollRatio - 0.65) / 0.35).clamp(0.0, 1.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // 1층: 소형 메타 텍스트 (위치 정보 또는 일정 정보 + D-day)
                            if (city.isNotEmpty || country.isNotEmpty)
                              Text(
                                '${city.isNotEmpty ? city : country}$statusSuffix',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.65),
                                  letterSpacing: 0.8,
                                ),
                                overflow: TextOverflow.ellipsis,
                              )
                            else
                              Text(
                                '${trip.startDate} — ${trip.endDate}$statusSuffix',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.65),
                                  letterSpacing: 0.8,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            Gaps.h2,
                            // 2층: 웅장한 볼드 타이틀
                            Text(
                              trip.title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: -0.3,
                                shadows: [
                                  Shadow(
                                    color: Colors.black26,
                                    offset: Offset(0, 1),
                                    blurRadius: 3,
                                  ),
                                ],
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // 접혔을 때 상단바 밑부분에 얹어질 정교한 은그라데이션 한 줄 선 (탭바와의 경계를 세련되게 장식)
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Opacity(
                      opacity: scrollRatio,
                      child: Container(
                        height: 0.5,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0.0),
                              Colors.white.withValues(alpha: 0.12),
                              Colors.white.withValues(alpha: 0.0),
                            ],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              bottom: PreferredSize(
                preferredSize: Size.fromHeight(tabBarHeight),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: ColoredBox(
                    color: colors.background,
                    child: WorkspaceTabBar(
                      selectedIndex: widget.selectedIndex,
                      onTabSelected: widget.onTabSelected,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 헤더 정보 블록(D-Day 배지·제목·날짜). 화면 글자 배율 그대로 제 높이로
/// 그리며, 헤더가 그만큼 자리를 잡도록 [heightOf]가 같은 높이를 알려 준다.
class _TripInfoBlock extends StatelessWidget {
  const _TripInfoBlock({
    required this.status,
    required this.title,
    required this.dates,
  });

  /// 비어 있으면 배지를 그리지 않는다.
  final String status;
  final String title;
  final String dates;

  static const TextStyle _statusStyle = TextStyle(
    color: Colors.white,
    fontSize: 11,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle _titleStyle = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w700,
    color: Colors.white,
    letterSpacing: -0.5,
    shadows: [
      Shadow(color: Colors.black38, offset: Offset(0, 1), blurRadius: 4),
    ],
  );
  static const TextStyle _datesStyle = TextStyle(
    fontSize: 12,
    color: Colors.white,
  );
  static const double _calendarSize = 12;

  static double heightOf(
    BuildContext context, {
    required String status,
    required String title,
    required String dates,
  }) {
    double line(String text, TextStyle style) =>
        textExtent(context, text, style).height;
    return (status.isEmpty
            ? 0.0
            : 2 * AppSpacing.s4 + line(status, _statusStyle) + AppSpacing.s10) +
        line(title, _titleStyle) +
        AppSpacing.s6 +
        math.max(_calendarSize, line(dates, _datesStyle));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // D-Day 배지
        if (status.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s10,
              vertical: AppSpacing.s4,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(status, style: _statusStyle),
          ),
          Gaps.h10,
        ],
        Text(title, style: _titleStyle, overflow: TextOverflow.ellipsis),
        Gaps.h6,
        Row(
          children: [
            const Icon(
              Icons.calendar_today_outlined,
              size: _calendarSize,
              color: Colors.white70,
            ),
            Gaps.w6,
            Expanded(
              child: Text(
                dates,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _datesStyle,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isDestructive = false,
    this.showLabel = true,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool isDestructive;
  final bool showLabel;

  static const TextStyle _labelStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );
  static const double _iconSize = 16;

  /// 라벨 버튼이 차지하는 크기. 버튼 글자는 테마의 labelLarge를 물려받는다.
  /// 아이콘과 글자 사이는 글자가 커지면 좁아지므로(8→4) 폭은 가장 넓은 경우로
  /// 센다.
  static Size labelledSize(BuildContext context, String label) {
    final text = textExtent(
      context,
      label,
      Theme.of(context).textTheme.labelLarge!.merge(_labelStyle),
    );
    return Size(
      2 * AppSpacing.s10 + _iconSize + AppSpacing.s8 + text.width,
      math.max(_headerActionHeight, text.height),
    );
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor =
        isDestructive
            ? Colors.red.withValues(alpha: 0.8)
            : Colors.white.withValues(alpha: 0.2);

    return Semantics(
      label: label,
      button: true,
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child:
            showLabel
                ? TextButton.icon(
                  onPressed: onPressed,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: backgroundColor,
                    minimumSize: const Size(44, 36),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s10,
                    ),
                    shape: const StadiumBorder(),
                  ).withPressMark(context),
                  icon: Icon(icon, size: _iconSize),
                  label: Text(label, maxLines: 1, style: _labelStyle),
                )
                : SizedBox(
                  width: _headerActionHeight,
                  height: _headerActionHeight,
                  child: IconButton(
                    onPressed: onPressed,
                    style: const ButtonStyle().pressedWith(PressMark.onStrong),
                    padding: EdgeInsets.zero,
                    icon: CircleAvatar(
                      radius: 18,
                      backgroundColor: backgroundColor,
                      child: Icon(icon, size: 18, color: Colors.white),
                    ),
                  ),
                ),
      ),
    );
  }
}

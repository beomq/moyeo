import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/workspace/screens/member_management_screen.dart';

/// 헤더 블러를 제거하는 스크롤 비율 임계값.
/// 이 값 이상 접히면 BackdropFilter 블러를 끄고 정적 그라데이션만 유지한다.
const double kHeaderBlurCollapseThreshold = 0.6;

class WorkspaceSliverHeader extends ConsumerStatefulWidget {
  final TripWorkspace workspace;
  final String dDayText;
  final bool isOwner;
  final ScrollController scrollController;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;

  const WorkspaceSliverHeader({
    super.key,
    required this.workspace,
    required this.dDayText,
    required this.isOwner,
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

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final metrics = AdaptiveLayout.fromWidth(constraints.crossAxisExtent);
        return ValueListenableBuilder<double>(
          valueListenable: _scrollNotifier,
          builder: (context, scrollOffset, child) {
            final trip = widget.workspace.trip;
            final colors = AppColors.of(context);
            String coverUrl = "";
            Map<String, dynamic> descMap = {};
            try {
              if (trip.description.startsWith("{")) {
                descMap = jsonDecode(trip.description);
                final path = descMap['coverImageUrl'] ?? "";
                if (path.isNotEmpty) {
                  if (path.startsWith('/api/places/photo')) {
                    final encodedName =
                        Uri.parse(path).queryParameters['name'] ?? '';
                    coverUrl = Config.googlePlacesPhotoUrlFromEncodedName(
                      encodedName,
                    );
                  } else if (path.startsWith('/api')) {
                    coverUrl = path;
                  } else {
                    coverUrl = toPublicStorageUrl(path);
                  }
                }
              }
            } catch (_) {}

            final String country = descMap['country'] ?? '';
            final String city = descMap['city'] ?? '';

            final double statusBarHeight = MediaQuery.of(context).padding.top;
            final double expandedHeight = metrics.isCompact ? 220.0 : 240.0;
            final double horizontalInset =
                metrics.isCompact ? AppSpacing.s20 : metrics.horizontalPadding;
            final double contentBottom = metrics.isCompact ? 80.0 : 88.0;
            final double collapsedTitleInset = metrics.isCompact ? 64.0 : 96.0;

            // 스크롤 오프셋을 기반으로 비율을 직접 도출합니다.
            final double collapseDistance = expandedHeight - kToolbarHeight;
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
                  if (coverUrl.isNotEmpty)
                    Opacity(
                      opacity: imageOpacity,
                      child: AppNetworkImage(
                        imageUrl: coverUrl,
                        width: metrics.width,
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
                  // 아래 영역: 사진과 함께 정보 (D-Day 배지, 여행 타이틀, 날짜) - 스크롤에 따라 페이드아웃 (35% 시점에 조기 페이드아웃)
                  Positioned(
                    bottom: contentBottom,
                    left: horizontalInset,
                    right: horizontalInset,
                    child: Opacity(
                      opacity: (1.0 - (scrollRatio / 0.35)).clamp(0.0, 1.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // D-Day 배지
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.s10,
                              vertical: AppSpacing.s4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              widget.dDayText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Gaps.h10,
                          Text(
                            trip.title,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: -0.5,
                              shadows: [
                                Shadow(
                                  color: Colors.black38,
                                  offset: Offset(0, 1),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Gaps.h6,
                          Row(
                            children: [
                              const Icon(
                                Icons.calendar_today_outlined,
                                size: 12,
                                color: Colors.white70,
                              ),
                              Gaps.w6,
                              Expanded(
                                child: Text(
                                  '${trip.startDate} — ${trip.endDate}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  // 상단 컨트롤 바 영역: 뒤로가기 및 우측 설정/권한/수정 버튼들 배치 (Y축 상태바 아래에 정밀 정렬)
                  Positioned(
                    top: actualStatusBarHeight + 8,
                    left: horizontalInset,
                    right: horizontalInset,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // 좌측 뒤로가기 버튼 (접혔을 땐 배경을 더욱 미니멀하게 투명화하여 아이콘에 집중)
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(
                                alpha: (0.25 - (scrollRatio * 0.13)).clamp(
                                  0.0,
                                  1.0,
                                ),
                              ),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        // 우측 액션 버튼들 (스크롤에 따라 페이드아웃, 35% 시점에 조기 페이드아웃 및 터치 차단)
                        Expanded(
                          child: Opacity(
                            opacity: (1.0 - (scrollRatio / 0.35)).clamp(
                              0.0,
                              1.0,
                            ),
                            child: IgnorePointer(
                              ignoring: scrollRatio > 0.35,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      GestureDetector(
                                        onTap:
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
                                                          isOwner:
                                                              widget.isOwner,
                                                        ),
                                              ),
                                            ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: AppSpacing.s12,
                                            vertical: AppSpacing.s6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(
                                              alpha: 0.2,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: const Text(
                                            '설정/권한',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Gaps.w8,
                                      if (widget.isOwner)
                                        GestureDetector(
                                          onTap:
                                              () => showWorkspaceSettingsDialog(
                                                context,
                                                ref,
                                                widget.workspace,
                                                widget.isOwner,
                                              ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: AppSpacing.s12,
                                              vertical: AppSpacing.s6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(
                                                alpha: 0.2,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: const [
                                                Icon(
                                                  Icons.edit_outlined,
                                                  size: 12,
                                                  color: Colors.white,
                                                ),
                                                Gaps.w4,
                                                Text(
                                                  '여행 수정',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        )
                                      else
                                        GestureDetector(
                                          onTap:
                                              () => leaveTripWorkspace(
                                                context,
                                                ref,
                                                widget.workspace.trip.id,
                                              ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: AppSpacing.s12,
                                              vertical: AppSpacing.s6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.red.withValues(
                                                alpha: 0.8,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: const [
                                                Icon(
                                                  Icons.exit_to_app,
                                                  size: 12,
                                                  color: Colors.white,
                                                ),
                                                Gaps.w4,
                                                Text(
                                                  '여행 나가기',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 접혔을 때 상단 고급 매거진풍 타이틀 (2줄 서브메타+메인 레이어 구조, 스무스 페이드인 - 65% 이상에서 페이드인 시작)
                  Positioned(
                    top: actualStatusBarHeight,
                    left: collapsedTitleInset,
                    right: collapsedTitleInset,
                    height: kToolbarHeight,
                    child: Opacity(
                      opacity: ((scrollRatio - 0.65) / 0.35).clamp(0.0, 1.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // 1층: 소형 메타 텍스트 (위치 정보 또는 일정 정보 + D-day)
                          if (city.isNotEmpty || country.isNotEmpty)
                            Text(
                              '${city.isNotEmpty ? city : country} • ${widget.dDayText}',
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
                              '${trip.startDate} — ${trip.endDate} • ${widget.dDayText}',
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
                preferredSize: const Size.fromHeight(48.0),
                child: Container(
                  color: colors.background, // 탭바 배경을 단색으로 채워줌
                  child: WorkspaceTabBar(
                    selectedIndex: widget.selectedIndex,
                    onTabSelected: widget.onTabSelected,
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

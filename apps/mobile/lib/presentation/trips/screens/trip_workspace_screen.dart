import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import '../../../data/models/trip_models.dart';
import '../viewmodels/trip_workspace_viewmodel.dart';
import 'tabs/trip_dashboard_tab.dart';
import 'tabs/trip_schedule_tab.dart';
import 'tabs/trip_expenses_tab.dart';
import 'tabs/trip_shopping_tab.dart';
import '../../common_widgets/custom_dropdown.dart';
import 'tabs/trip_photos_tab.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/util/storage_url.dart';
import '../../common_widgets/loading_indicator.dart';

class TripWorkspaceScreen extends ConsumerStatefulWidget {
  final String tripId;

  const TripWorkspaceScreen({super.key, required this.tripId});

  @override
  ConsumerState<TripWorkspaceScreen> createState() =>
      _TripWorkspaceScreenState();
}

class _TripWorkspaceScreenState extends ConsumerState<TripWorkspaceScreen> {
  int _selectedIndex = 1; // 기본선택: '일정' 탭 (시안 이미지 기준)
  late ScrollController _scrollController;
  double _scrollOffset = 0.0;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _scrollController.addListener(() {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;

      if (_scrollController.hasClients) {
        setState(() {
          _scrollOffset = _scrollController.offset;
        });
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Widget _buildSliverAppBar(
    BuildContext context,
    TripWorkspace workspace,
    String dDayText,
    bool isOwner,
  ) {
    final trip = workspace.trip;
    String coverUrl = "";
    Map<String, dynamic> descMap = {};
    try {
      if (trip.description.startsWith("{")) {
        descMap = jsonDecode(trip.description);
        final path = descMap['coverImageUrl'] ?? "";
        if (path.isNotEmpty) {
          if (path.startsWith('/api')) {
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

    // 스크롤 오프셋을 기반으로 비율을 직접 도출합니다.
    // 최대 접힘 오프셋은 expandedHeight (220) - kToolbarHeight (56) = 164.0 입니다.
    final double scrollRatio = (_scrollOffset / 164.0).clamp(0.0, 1.0);

    // 스크롤 높이 상태바 포함 여부 동적 체크
    final bool hasStatusBar = statusBarHeight > 0.0;
    final double actualStatusBarHeight = hasStatusBar ? statusBarHeight : 0.0;

    // 이미지는 스크롤이 60% 이상 진행되면 완전히 사라지게 합니다.
    final double imageOpacity = (1.0 - (scrollRatio / 0.6)).clamp(0.0, 1.0);

    return SliverAppBar(
      pinned: true,
      expandedHeight: 220.0,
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
              child:
                  coverUrl.startsWith('file://')
                      ? Image.file(
                        File(Uri.parse(coverUrl).toFilePath()),
                        fit: BoxFit.cover,
                      )
                      : Image.network(coverUrl, fit: BoxFit.cover),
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
          // 글래스모피즘 블러 효과 (스크롤할수록 스무스하고 강력하게 블러가 먹으며, 은은한 유리 질감 추가)
          if (scrollRatio > 0.0)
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
            bottom: 80.0,
            left: 20.0,
            right: 20.0,
            child: Opacity(
              opacity: (1.0 - (scrollRatio / 0.35)).clamp(0.0, 1.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // D-Day 배지
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      dDayText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    trip.title,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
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
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.calendar_today_outlined,
                        size: 12,
                        color: Colors.white70,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${trip.startDate} — ${trip.endDate}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white,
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
            left: 20,
            right: 20,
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
                        alpha: (0.25 - (scrollRatio * 0.13)).clamp(0.0, 1.0),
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
                Opacity(
                  opacity: (1.0 - (scrollRatio / 0.35)).clamp(0.0, 1.0),
                  child: IgnorePointer(
                    ignoring: scrollRatio > 0.35,
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap:
                              () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder:
                                      (context) => MemberManagementScreen(
                                        tripId: workspace.trip.id,
                                        isOwner: isOwner,
                                      ),
                                ),
                              ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(20),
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
                        const SizedBox(width: 8),
                        if (isOwner)
                          GestureDetector(
                            onTap:
                                () => _showEditTripDialog(
                                  context,
                                  workspace,
                                  isOwner,
                                ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: const [
                                  Icon(
                                    Icons.edit_outlined,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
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
                            onTap: () => _leaveTrip(context, workspace.trip.id),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.red.withValues(alpha: 0.8),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: const [
                                  Icon(
                                    Icons.exit_to_app,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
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
              ],
            ),
          ),
          // 접혔을 때 상단 고급 매거진풍 타이틀 (2줄 서브메타+메인 레이어 구조, 스무스 페이드인 - 65% 이상에서 페이드인 시작)
          Positioned(
            top: actualStatusBarHeight,
            left: 68,
            right: 68,
            height: kToolbarHeight,
            child: Opacity(
              opacity: ((scrollRatio - 0.65) / 0.35).clamp(0.0, 1.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // 1층: 소형 메타 텍스트 (위치 정보 또는 일정 정보 + D-day)
                  if (city.isNotEmpty || country.isNotEmpty)
                    Text(
                      '${city.isNotEmpty ? city : country} • $dDayText',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.65),
                        letterSpacing: 0.8,
                      ),
                      overflow: TextOverflow.ellipsis,
                    )
                  else
                    Text(
                      '${trip.startDate} — ${trip.endDate} • $dDayText',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.65),
                        letterSpacing: 0.8,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  const SizedBox(height: 2),
                  // 2층: 웅장한 볼드 타이틀
                  Text(
                    trip.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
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
          color: AppColors.of(context).background, // 탭바 배경을 단색으로 채워줌
          child: _buildTabBar(),
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    final tabs = ['홈', '일정', '경비', '사진', '쇼핑'];

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.of(context).border, width: 0.5),
        ),
      ),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final isSelected = _selectedIndex == index;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() {
                  _selectedIndex = index;
                });
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color:
                          isSelected ? AppColors.primary : Colors.transparent,
                      width: 2.0,
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  tabs[index],
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color:
                        isSelected
                            ? AppColors.primary
                            : AppColors.of(context).textSecondary,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildTabContent(TripWorkspace workspace) {
    switch (_selectedIndex) {
      case 0:
        return TripDashboardTab(workspace: workspace);
      case 1:
        return TripScheduleTab(workspace: workspace);
      case 2:
        return TripExpensesTab(workspace: workspace);
      case 3:
        return TripPhotosTab(workspace: workspace);
      case 4:
        return TripShoppingTab(workspace: workspace);
      default:
        return TripScheduleTab(workspace: workspace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );

    return workspaceState.when(
      initial: () => const Scaffold(body: Center(child: LoadingIndicator())),
      loading:
          () => const Scaffold(
            body: Center(child: LoadingIndicator(message: '여행 정보를 불러오는 중...')),
          ),
      success: (workspace) {
        // 오늘 날짜 기준 D-Day 계산
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final start = DateTime.tryParse(workspace.trip.startDate) ?? today;
        final end = DateTime.tryParse(workspace.trip.endDate) ?? today;

        String dDayText = '';
        if ((today.isAfter(start) || today.isAtSameMomentAs(start)) &&
            (today.isBefore(end) || today.isAtSameMomentAs(end))) {
          dDayText = '여행 중';
        } else {
          final diff = start.difference(today).inDays;
          dDayText = 'D-$diff';
        }

        final currentUserId = Supabase.instance.client.auth.currentUser?.id;
        final isOwner = workspace.members.any(
          (m) => m.id == currentUserId && m.role == 'owner',
        );

        return Scaffold(
          backgroundColor: AppColors.of(context).background,
          body: NestedScrollView(
            key: PageStorageKey('trip_workspace_scroll_${widget.tripId}'),
            controller: _scrollController,
            headerSliverBuilder: (
              BuildContext context,
              bool innerBoxIsScrolled,
            ) {
              return <Widget>[
                _buildSliverAppBar(context, workspace, dDayText, isOwner),
              ];
            },
            body: _buildTabContent(workspace),
          ),
        );
      },
      error:
          (message) => Scaffold(
            appBar: AppBar(title: const Text('오류')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 64,
                      color: Colors.red,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 16, color: Colors.red),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed:
                          () => ref
                              .read(
                                tripWorkspaceViewModelProvider(
                                  widget.tripId,
                                ).notifier,
                              )
                              .loadWorkspace(widget.tripId),
                      icon: const Icon(Icons.refresh),
                      label: const Text('다시 시도'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  void _showEditTripDialog(
    BuildContext context,
    TripWorkspace workspace,
    bool isOwner,
  ) {
    if (!isOwner) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('여행 정보는 여행장(Owner)만 수정할 수 있습니다.')),
      );
      return;
    }

    final client = Supabase.instance.client;
    final titleController = TextEditingController(text: workspace.trip.title);
    String baseCurrency = workspace.trip.baseCurrency;
    DateTime startDate =
        DateTime.tryParse(workspace.trip.startDate) ?? DateTime.now();
    DateTime endDate =
        DateTime.tryParse(workspace.trip.endDate) ?? DateTime.now();

    // Parse description JSON
    Map<String, dynamic> descMap = {};
    try {
      if (workspace.trip.description.startsWith('{')) {
        descMap = jsonDecode(workspace.trip.description);
      }
    } catch (_) {}

    String country = descMap['country'] ?? '';
    String city = descMap['city'] ?? '';
    String? existingCoverPath = descMap['coverImageUrl'];

    XFile? pickedImageFile;
    String? selectedImageName;
    bool isImageDeleted = false;

    // Helper to get remote cover image URL
    String getCoverImageUrl(String path) {
      if (path.startsWith('/api')) {
        return path;
      }
      return toPublicStorageUrl(path);
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder:
          (context) => StatefulBuilder(
            builder: (context, setModalState) {
              final hasCover =
                  existingCoverPath != null && existingCoverPath.isNotEmpty;

              InputDecoration inputDeco(String label) {
                return InputDecoration(
                  filled: true,
                  fillColor:
                      isDark
                          ? const Color(0xFF1E1E24)
                          : const Color(0xFFF9FAFB),
                  labelText: label,
                  labelStyle: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: AppColors.primary,
                      width: 1.5,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                );
              }

              Widget buildDateSelector(
                String label,
                DateTime date,
                VoidCallback onTap,
              ) {
                return Expanded(
                  child: InkWell(
                    onTap: onTap,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isDark
                                ? const Color(0xFF1E1E24)
                                : const Color(0xFFF9FAFB),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color:
                              isDark
                                  ? const Color(0xFF2A2A38)
                                  : Colors.grey.shade200,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  date.toIso8601String().substring(0, 10),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return Dialog(
                backgroundColor:
                    isDark ? const Color(0xFF161619) : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 24,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '여행 정보 수정',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF1F5F9),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.close,
                                size: 18,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: titleController,
                        decoration: inputDeco('여행 제목 *'),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '국가 (수정 불가)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 14,
                                  ),
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.grey.shade200,
                                    ),
                                  ),
                                  child: Text(
                                    country.isNotEmpty ? country : '없음',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '도시 (수정 불가)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 14,
                                  ),
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: Colors.grey.shade200,
                                    ),
                                  ),
                                  child: Text(
                                    city.isNotEmpty ? city : '없음',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          buildDateSelector('시작일', startDate, () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: startDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2030),
                            );
                            if (picked != null) {
                              setModalState(() {
                                startDate = picked;
                                if (endDate.isBefore(startDate)) {
                                  endDate = startDate;
                                }
                              });
                            }
                          }),
                          const SizedBox(width: 12),
                          buildDateSelector('종료일', endDate, () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: endDate,
                              firstDate: startDate,
                              lastDate: DateTime(2030),
                            );
                            if (picked != null) {
                              setModalState(() {
                                endDate = picked;
                              });
                            }
                          }),
                        ],
                      ),
                      const SizedBox(height: 12),
                      CustomDropdownFormField<String>(
                        value: baseCurrency,
                        decoration: inputDeco('대표 통화'),
                        items: const [
                          DropdownMenuItem(
                            value: 'KRW',
                            child: Text('KRW (₩)'),
                          ),
                          DropdownMenuItem(
                            value: 'JPY',
                            child: Text('JPY (¥)'),
                          ),
                          DropdownMenuItem(
                            value: 'USD',
                            child: Text('USD (\$)'),
                          ),
                          DropdownMenuItem(
                            value: 'EUR',
                            child: Text('EUR (€)'),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() {
                              baseCurrency = val;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '커버 이미지 업로드',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      GestureDetector(
                        onTap: () async {
                          try {
                            final picker = ImagePicker();
                            final img = await picker.pickImage(
                              source: ImageSource.gallery,
                            );
                            if (img != null) {
                              setModalState(() {
                                pickedImageFile = img;
                                selectedImageName = img.name;
                                isImageDeleted = false;
                              });
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('이미지 선택 실패: $e')),
                              );
                            }
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9FAFB),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.grey.shade300,
                                  ),
                                ),
                                child: Text(
                                  '파일 선택',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  selectedImageName ??
                                      ((hasCover && !isImageDeleted)
                                          ? '기존 이미지 사용 중'
                                          : '선택한 파일 없음'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (pickedImageFile != null ||
                          (hasCover && !isImageDeleted)) ...[
                        const SizedBox(height: 12),
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: double.infinity,
                                height: 120,
                                color: Colors.grey.shade100,
                                child:
                                    pickedImageFile != null
                                        ? Image.file(
                                          File(pickedImageFile!.path),
                                          fit: BoxFit.cover,
                                        )
                                        : Image.network(
                                          getCoverImageUrl(
                                            existingCoverPath ?? '',
                                          ),
                                          fit: BoxFit.cover,
                                          errorBuilder:
                                              (_, __, ___) => const Center(
                                                child: Icon(
                                                  Icons.broken_image,
                                                  color: Colors.grey,
                                                ),
                                              ),
                                        ),
                              ),
                            ),
                            Positioned(
                              top: 8,
                              right: 8,
                              child: GestureDetector(
                                onTap: () {
                                  setModalState(() {
                                    pickedImageFile = null;
                                    selectedImageName = null;
                                    if (hasCover) {
                                      isImageDeleted = true;
                                    }
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: Colors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context),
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
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () async {
                                if (titleController.text.trim().isEmpty) return;
                                Navigator.pop(context);

                                try {
                                  String? newCoverPath = existingCoverPath;
                                  if (isImageDeleted) {
                                    newCoverPath = null;
                                  }

                                  if (pickedImageFile != null) {
                                    final storagePath =
                                        'trips/${workspace.trip.id}/cover_${DateTime.now().millisecondsSinceEpoch}.jpg';
                                    await client.storage
                                        .from('trip-assets')
                                        .upload(
                                          storagePath,
                                          File(pickedImageFile!.path),
                                        );
                                    newCoverPath = storagePath;
                                  }

                                  final newDesc = jsonEncode({
                                    'country': country,
                                    'city': city,
                                    'coverImageUrl': newCoverPath,
                                  });

                                  await client
                                      .from('trips')
                                      .update({
                                        'title': titleController.text.trim(),
                                        'start_date': startDate
                                            .toIso8601String()
                                            .substring(0, 10),
                                        'end_date': endDate
                                            .toIso8601String()
                                            .substring(0, 10),
                                        'base_currency': baseCurrency,
                                        'description': newDesc,
                                      })
                                      .eq('id', workspace.trip.id);

                                  await ref
                                      .read(
                                        tripWorkspaceViewModelProvider(
                                          workspace.trip.id,
                                        ).notifier,
                                      )
                                      .loadWorkspace(workspace.trip.id);

                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('여행 정보가 성공적으로 수정되었습니다.'),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('여행 정보 수정 실패: $e'),
                                      ),
                                    );
                                  }
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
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
                                '수정 완료',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Divider(color: Color(0xFFE2E8F0), height: 1),
                      const SizedBox(height: 20),
                      Text(
                        '여행을 삭제하면 사진, 일정, 장소, 경비 기록이 모두 함께 삭제됩니다. 삭제 후에는 되돌릴 수 없습니다.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(context);
                          await _deleteTrip(context, workspace.trip.id);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFEF2F2),
                          foregroundColor: const Color(0xFFEF4444),
                          side: const BorderSide(color: Color(0xFFFCA5A5)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: const Text(
                          '여행 삭제하기',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
    );
  }

  Future<void> _leaveTrip(BuildContext context, String tripId) async {
    final client = Supabase.instance.client;
    final currentUserId = client.auth.currentUser?.id;
    if (currentUserId == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('여행 나가기 🚪'),
            content: const Text('이 여행에서 나가시겠습니까? 참여 멤버에서 탈퇴처리 됩니다.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('취소'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('나가기'),
              ),
            ],
          ),
    );

    if (confirm == true) {
      try {
        await client
            .from('trip_members')
            .delete()
            .eq('trip_id', tripId)
            .eq('user_id', currentUserId);

        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('여행을 탈퇴했습니다.')));
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('여행 나가기 실패: $e')));
        }
      }
    }
  }

  Future<void> _deleteTrip(BuildContext context, String tripId) async {
    final client = Supabase.instance.client;
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('여행 삭제'),
            content: const Text(
              '정말로 이 여행을 삭제하시겠습니까?\n해당 여행의 모든 일정, 지출 및 사진 데이터가 함께 영구 삭제되며 복구할 수 없습니다.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('취소'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('삭제'),
              ),
            ],
          ),
    );

    if (confirm == true) {
      try {
        final photosData = await client
            .from('photos')
            .select('storage_path')
            .eq('trip_id', tripId);
        final List<String> paths =
            (photosData as List)
                .map((p) => p['storage_path'] as String)
                .toList();
        if (paths.isNotEmpty) {
          await client.storage.from('trip-assets').remove(paths);
        }

        await client.from('trips').delete().eq('id', tripId);

        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('여행이 삭제되었습니다.')));
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('여행 삭제 실패: $e')));
        }
      }
    }
  }
}

// standalone Member Management Screen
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
    final client = Supabase.instance.client;
    final currentUserId = client.auth.currentUser?.id;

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
                                      try {
                                        await client
                                            .from('trip_members')
                                            .update({'role': val})
                                            .eq('trip_id', workspace.trip.id)
                                            .eq('user_id', member.id);

                                        await ref
                                            .read(
                                              tripWorkspaceViewModelProvider(
                                                workspace.trip.id,
                                              ).notifier,
                                            )
                                            .loadWorkspace(workspace.trip.id);
                                      } catch (e) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text('권한 변경 실패: $e'),
                                            ),
                                          );
                                        }
                                      }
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

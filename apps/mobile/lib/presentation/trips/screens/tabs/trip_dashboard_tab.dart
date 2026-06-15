import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/avatar_helper.dart';
import '../../viewmodels/trip_dashboard_viewmodel.dart';
import '../../viewmodels/trip_dashboard_state.dart';
import '../../viewmodels/trip_workspace_viewmodel.dart';

class TripDashboardTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripDashboardTab({super.key, required this.workspace});

  @override
  ConsumerState<TripDashboardTab> createState() => _TripDashboardTabState();
}

class _TripDashboardTabState extends ConsumerState<TripDashboardTab> {
  String? _currentUserId;
  late String _currentUserRole;
  late bool _isOwner;
  late bool _isViewer;
  String _treasurerId = "";

  @override
  void initState() {
    super.initState();
    _currentUserId = Supabase.instance.client.auth.currentUser?.id;
    _updateRoles();
    _triggerInit();
  }

  @override
  void didUpdateWidget(covariant TripDashboardTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace != widget.workspace) {
      _currentUserId = Supabase.instance.client.auth.currentUser?.id;
      _updateRoles();
      _triggerInit();
    }
  }

  void _updateRoles() {
    final member = widget.workspace.members.firstWhere(
      (m) => m.id == _currentUserId,
      orElse:
          () => TripMember(
            id: _currentUserId ?? '',
            name: '사용자',
            role: 'viewer',
            status: 'accepted',
          ),
    );
    _currentUserRole = member.role;
    _isOwner = _currentUserRole == 'owner';
    _isViewer = _currentUserRole == 'viewer';

    // Parse Treasurer
    try {
      if (widget.workspace.trip.description.startsWith("{")) {
        final parsed = jsonDecode(widget.workspace.trip.description);
        _treasurerId = parsed['treasurerId'] ?? "";
      }
    } catch (_) {}

    if (_treasurerId.isEmpty) {
      final owner = widget.workspace.members.firstWhere(
        (m) => m.role == 'owner',
        orElse:
            () =>
                widget.workspace.members.isNotEmpty
                    ? widget.workspace.members.first
                    : TripMember(
                      id: '',
                      name: '',
                      role: 'owner',
                      status: 'accepted',
                    ),
      );
      _treasurerId = owner.id;
    }
  }

  void _triggerInit() {
    Future.microtask(() {
      ref
          .read(
            tripDashboardViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(widget.workspace);
    });
  }

  // Helper to parse cover image url
  String _getCoverImageUrl() {
    try {
      if (widget.workspace.trip.description.startsWith("{")) {
        final parsed = jsonDecode(widget.workspace.trip.description);
        final path = parsed['coverImageUrl'] ?? "";
        if (path.isNotEmpty) {
          if (path.startsWith('http') || path.startsWith('/api')) {
            return path;
          }
          return Supabase.instance.client.storage
              .from('trip-assets')
              .getPublicUrl(path);
        }
      }
    } catch (_) {}
    return "";
  }

  // D-Day Display Text
  String _getDayDisplayText() {
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    try {
      final start = DateTime.parse(widget.workspace.trip.startDate);
      final end = DateTime.parse(widget.workspace.trip.endDate);
      final startDate = DateTime(start.year, start.month, start.day);
      final endDate = DateTime(end.year, end.month, end.day);

      if (todayDate.isBefore(startDate)) {
        final diff = startDate.difference(todayDate).inDays;
        return '여행 시작 D-$diff';
      } else if (todayDate.isAfter(endDate)) {
        return '여행 종료';
      } else {
        final diff = todayDate.difference(startDate).inDays + 1;
        return '여행 $diff일차';
      }
    } catch (_) {
      return '여행 중';
    }
  }

  String _currencySymbol(String currency) {
    return currency == "JPY"
        ? "¥"
        : currency == "USD"
        ? "\$"
        : "₩";
  }

  // invite link generator
  Future<void> _handleInviteShare(String role) async {
    if (_currentUserId == null) return;
    try {
      final response =
          await Supabase.instance.client
              .from('trip_invites')
              .insert({
                'trip_id': widget.workspace.trip.id,
                'role': role,
                'created_by': _currentUserId,
              })
              .select('token')
              .single();

      final token = response['token'] as String;
      final inviteLink = 'io.moyeo://trips/invite/$token';
      final webInviteLink =
          'https://trip-compass-moyeo.vercel.app/trips/invite/$token';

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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('초대 링크 생성 실패: $e')));
      }
    }
  }

  // edit trip details
  void _showEditTripSheet() {
    final titleController = TextEditingController(
      text: widget.workspace.trip.title,
    );
    String startDateStr = widget.workspace.trip.startDate;
    String endDateStr = widget.workspace.trip.endDate;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder:
          (context) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
              left: 24,
              right: 24,
              top: 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '여행 정보 수정',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: titleController,
                    decoration: const InputDecoration(
                      labelText: '여행 제목',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          readOnly: true,
                          decoration: InputDecoration(
                            labelText: '시작일',
                            hintText: startDateStr,
                            border: const OutlineInputBorder(),
                            suffixIcon: const Icon(Icons.calendar_today),
                          ),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate:
                                  DateTime.tryParse(startDateStr) ??
                                  DateTime.now(),
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2030),
                            );
                            if (picked != null) {
                              setState(() {
                                startDateStr =
                                    "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          readOnly: true,
                          decoration: InputDecoration(
                            labelText: '종료일',
                            hintText: endDateStr,
                            border: const OutlineInputBorder(),
                            suffixIcon: const Icon(Icons.calendar_today),
                          ),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate:
                                  DateTime.tryParse(endDateStr) ??
                                  DateTime.now(),
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2030),
                            );
                            if (picked != null) {
                              setState(() {
                                endDateStr =
                                    "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () async {
                      if (titleController.text.trim().isEmpty) return;
                      try {
                        await Supabase.instance.client
                            .from('trips')
                            .update({
                              'title': titleController.text.trim(),
                              'start_date': startDateStr,
                              'end_date': endDateStr,
                            })
                            .eq('id', widget.workspace.trip.id);

                        // Refresh
                        await ref
                            .read(
                              tripWorkspaceViewModelProvider(
                                widget.workspace.trip.id,
                              ).notifier,
                            )
                            .loadWorkspace(widget.workspace.trip.id);

                        if (context.mounted) {
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('여행 정보가 수정되었습니다.')),
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('여행 정보 수정 실패: $e')),
                          );
                        }
                      }
                    },
                    child: const Text(
                      '저장하기',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
    );
  }

  // leave or delete trip
  Future<void> _handleLeaveOrDeleteTrip() async {
    final client = Supabase.instance.client;
    if (_isOwner) {
      // Owner deletes the trip
      final confirm = await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: const Text('여행 삭제'),
              content: const Text(
                '정말로 이 여행을 삭제하시겠습니까?\n'
                '해당 여행의 모든 일정, 지출 및 사진 데이터가 함께 영구 삭제되며 복구할 수 없습니다.',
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
          // 1. Fetch photo storage paths and delete files
          final photosData = await client
              .from('photos')
              .select('storage_path')
              .eq('trip_id', widget.workspace.trip.id);
          final List<String> paths =
              (photosData as List)
                  .map((p) => p['storage_path'] as String)
                  .toList();
          if (paths.isNotEmpty) {
            await client.storage.from('trip-assets').remove(paths);
          }

          // 2. Delete Trip
          await client
              .from('trips')
              .delete()
              .eq('id', widget.workspace.trip.id);

          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('여행이 삭제되었습니다.')));
            Navigator.of(context).popUntil((route) => route.isFirst);
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('여행 삭제 실패: $e')));
          }
        }
      }
    } else {
      // Member leaves the trip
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

      if (confirm == true && _currentUserId != null) {
        try {
          await client
              .from('trip_members')
              .delete()
              .eq('trip_id', widget.workspace.trip.id)
              .eq('user_id', _currentUserId!);

          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('여행을 탈퇴했습니다.')));
            Navigator.of(context).popUntil((route) => route.isFirst);
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('여행 나가기 실패: $e')));
          }
        }
      }
    }
  }

  // change treasurer
  void _showTreasurerSelectDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      useRootNavigator: true,
      builder:
          (dialogContext) => Dialog(
            backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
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
                      const Text(
                        '총무 변경',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => Navigator.pop(dialogContext),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Color(0xFFF1F5F9),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close,
                            size: 16,
                            color: AppColors.textSecondary,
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
                      itemCount: widget.workspace.members.length,
                      itemBuilder: (context, index) {
                        final member = widget.workspace.members[index];
                        final isCurrentTreasurer = member.id == _treasurerId;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color:
                                isCurrentTreasurer
                                    ? AppColors.primary.withAlpha(8)
                                    : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color:
                                  isCurrentTreasurer
                                      ? AppColors.primary
                                      : Colors.grey.shade200,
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
                              await _changeTreasurer(member.id);
                            },
                            leading: CircleAvatar(
                              radius: 18,
                              backgroundColor: AppColors.primary.withAlpha(20),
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
                                          getAvatarUrl(
                                            member.avatarUrl!,
                                          ).isEmpty
                                      ? Text(
                                        member.name.isNotEmpty
                                            ? member.name.substring(0, 1)
                                            : 'M',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primary,
                                        ),
                                      )
                                      : null,
                            ),
                            title: Text(
                              member.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              member.role == 'owner' ? '여행장' : '메이트',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            trailing:
                                isCurrentTreasurer
                                    ? const Icon(
                                      Icons.check_circle,
                                      color: AppColors.primary,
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

  Future<void> _changeTreasurer(String newTreasurerId) async {
    final client = Supabase.instance.client;
    String country = "일본";
    String city = "가고시마";
    String coverUrl = "";

    try {
      if (widget.workspace.trip.description.startsWith('{')) {
        final parsed = jsonDecode(widget.workspace.trip.description);
        country = parsed['country'] ?? "일본";
        city = parsed['city'] ?? "가고시마";
        coverUrl = parsed['coverImageUrl'] ?? "";
      }
    } catch (_) {}

    final newDescription = jsonEncode({
      'country': country,
      'city': city,
      'coverImageUrl': coverUrl,
      'treasurerId': newTreasurerId,
    });

    try {
      await client
          .from('trips')
          .update({'description': newDescription})
          .eq('id', widget.workspace.trip.id);

      // Refresh workspace
      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('총무가 성공적으로 설정되었습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('총무 변경 실패: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: RefreshIndicator(
        onRefresh: () async {
          await ref
              .read(
                tripWorkspaceViewModelProvider(
                  widget.workspace.trip.id,
                ).notifier,
              )
              .loadWorkspace(widget.workspace.trip.id);
          _triggerInit();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    // Weather & Exchange cards Row
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildWeatherCard(dashboardState)),
                        const SizedBox(width: 12),
                        Expanded(child: _buildExchangeCard(dashboardState)),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Members Panel
                    _buildMembersPanel(),
                    const SizedBox(height: 16),

                    // Budget Card
                    if (!_isViewer) ...[
                      _buildExpenseOverviewCard(),
                      const SizedBox(height: 16),
                    ],

                    // Today Schedules Card
                    _buildTodaySchedulesCard(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Weather Card Builder
  Widget _buildWeatherCard(TripDashboardState state) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (state.weatherLoading) {
      return Container(
        height: 146,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161619) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
          ),
          boxShadow:
              isDark
                  ? []
                  : [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
        ),
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }

    final currentInfo = _getWeatherDesc(state.currentWeatherCode);
    final tomorrowInfo = _getWeatherDesc(state.tomorrowWeatherCode);

    final String currentTempStr =
        state.currentTemp != null
            ? '${state.currentTemp!.toStringAsFixed(0)}°'
            : '-°';
    final String tomorrowTempStr =
        state.currentTemp != null
            ? '${(state.currentTemp! - 2).toStringAsFixed(0)}°'
            : '21°';
    final String cityName = state.cityName.isNotEmpty ? state.cityName : '여행지';

    return Container(
      height: 146,
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
        ),
        boxShadow:
            isDark
                ? []
                : [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color:
                      isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  cityName,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color:
                        isDark
                            ? const Color(0xFF60A5FA)
                            : const Color(0xFF2563EB),
                  ),
                ),
              ),
              Icon(
                currentInfo.icon,
                size: 20,
                color:
                    isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '$currentTempStr ${currentInfo.text}',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppColors.textPrimary,
            ),
          ),
          const Spacer(),
          Text(
            '내일 $tomorrowTempStr • ${tomorrowInfo.text}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // Exchange Card Builder
  Widget _buildExchangeCard(TripDashboardState state) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (state.ratesLoading) {
      return Container(
        height: 146,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161619) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
          ),
          boxShadow:
              isDark
                  ? []
                  : [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
        ),
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }

    final base = widget.workspace.trip.baseCurrency;
    final target = state.targetCurrency;
    final rate = state.exchangeRate;

    double displayRate = 1.0;
    bool isFallback = rate == null || rate == 0;
    if (!isFallback) {
      displayRate = target == "JPY" ? (1.0 / rate) * 100 : (1.0 / rate);
    } else {
      if (target == "JPY") {
        displayRate = 963;
      } else if (target == "USD") {
        displayRate = 1350;
      } else {
        displayRate = 1000;
      }
    }

    final unit = target == "JPY" ? "100 JPY" : "1 $target";
    final String currencyTitle = target == "JPY" ? "원화 대비" : "실시간 환율";

    return Container(
      height: 146,
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
        ),
        boxShadow:
            isDark
                ? []
                : [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color:
                      isDark
                          ? const Color(0xFF064E3B)
                          : const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  currencyTitle,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color:
                        isDark
                            ? const Color(0xFF34D399)
                            : const Color(0xFF059669),
                  ),
                ),
              ),
              Icon(
                Icons.trending_up_rounded,
                size: 20,
                color:
                    isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '$unit ≈ ${displayRate.toStringAsFixed(0)}원',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: AppColors.textPrimary,
            ),
          ),
          const Spacer(),
          Text(
            isFallback
                ? '오프라인 기준 환율'
                : '1 KRW = ${rate.toStringAsFixed(4)} $target',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Place? _placeFor(ScheduleItem item) {
    if (item.placeId == null) return null;
    for (final place in widget.workspace.places) {
      if (place.id == item.placeId) return place;
    }
    return null;
  }

  // Members Panel Builder
  Widget _buildMembersPanel() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: AppColors.of(context).surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              RichText(
                text: TextSpan(
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                  children: [
                    const TextSpan(text: '여행 멤버 '),
                    TextSpan(
                      text: '${widget.workspace.members.length}명',
                      style: const TextStyle(color: AppColors.primary),
                    ),
                  ],
                ),
              ),
              if (!_isViewer)
                GestureDetector(
                  onTap: () {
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
                                              ? AppColors.primary.withOpacity(
                                                0.08,
                                              )
                                              : AppColors.of(context).surface,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color:
                                            isSelected
                                                ? AppColors.primary
                                                : AppColors.of(context).border,
                                        width: isSelected ? 2.0 : 1.0,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                title,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.bold,
                                                  color:
                                                      isSelected
                                                          ? AppColors.primary
                                                          : AppColors
                                                              .textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                desc,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color:
                                                      AppColors.textSecondary,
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
                                                  ? AppColors.primary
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
                                    isDark
                                        ? const Color(0xFF161619)
                                        : Colors.white,
                                insetPadding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(24.0),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.person_add_alt_1_rounded,
                                                color: AppColors.primary,
                                                size: 24,
                                              ),
                                              const SizedBox(width: 8),
                                              const Text(
                                                '여행 메이트 초대',
                                                style: TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                          GestureDetector(
                                            onTap:
                                                () => Navigator.pop(
                                                  dialogContext,
                                                ),
                                            child: const Icon(
                                              Icons.close,
                                              color: AppColors.textSecondary,
                                              size: 20,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        '초대할 링크의 권한을 선택해 주세요.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                      buildRoleOption(
                                        role: 'editor',
                                        title: '메이트 (편집 권한)',
                                        desc:
                                            '일정, 장소, 경비, 사진 추가 및 삭제 등 모든 편집 권한을 가집니다.',
                                      ),
                                      buildRoleOption(
                                        role: 'viewer',
                                        title: '게스트 (조회 권한)',
                                        desc:
                                            '일정을 조회하고 사진을 볼 수 있으나, 추가/삭제 및 다운로드는 제한됩니다.',
                                      ),
                                      const SizedBox(height: 20),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: OutlinedButton(
                                              onPressed:
                                                  () => Navigator.pop(
                                                    dialogContext,
                                                  ),
                                              style: OutlinedButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      vertical: 14,
                                                    ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                ),
                                                side: BorderSide(
                                                  color: Colors.grey.shade300,
                                                ),
                                              ),
                                              child: const Text(
                                                '취소',
                                                style: TextStyle(
                                                  color:
                                                      AppColors.textSecondary,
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
                                                _handleInviteShare(
                                                  selectedRole,
                                                );
                                              },
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor:
                                                    AppColors.primary,
                                                foregroundColor: Colors.white,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      vertical: 14,
                                                    ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                ),
                                                elevation: 0,
                                              ),
                                              child: const Text(
                                                '초대 링크 복사',
                                                style: TextStyle(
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
                  },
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
                final roleText = member.role == 'owner' ? '여행장' : '메이트';
                return Padding(
                  padding: const EdgeInsets.only(right: 18.0),
                  child: Column(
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
                            backgroundColor: AppColors.primary.withAlpha(20),
                            child: Text(
                              member.name.isNotEmpty
                                  ? member.name.substring(0, 1)
                                  : 'M',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                      const SizedBox(height: 6),
                      Text(
                        member.name,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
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

  // Budget Panel Builder
  Widget _buildExpenseOverviewCard() {
    final expenses = widget.workspace.expenses;
    final baseCurrency = widget.workspace.trip.baseCurrency;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final totalBudget = expenses
        .where((e) {
          if (!e.isDeposit) return false;
          if (e.note.startsWith('{') && e.note.endsWith('}')) {
            try {
              final parsed = jsonDecode(e.note);
              if (parsed['isRequest'] == true) {
                return parsed['requestStatus'] == 'completed';
              }
            } catch (_) {}
          }
          return true;
        })
        .fold<double>(0.0, (sum, e) => sum + e.amountBase);

    final totalSpent = expenses
        .where((e) => !e.isDeposit && e.payerType == 'shared')
        .fold<double>(0.0, (sum, e) => sum + e.amountBase);

    final double percent =
        totalBudget > 0 ? (totalSpent / totalBudget).clamp(0.0, 1.0) : 0.0;
    final int usagePercentage = (percent * 100).round();

    final isUnpaid = totalBudget == 0;

    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFE5E7EB),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 18,
                    color: AppColors.textPrimary,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '공금 예산 현황',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (_isOwner) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _showTreasurerSelectDialog,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withAlpha(20),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '총무 설정',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppColors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color:
                      isUnpaid
                          ? (isDark
                              ? const Color(0xFF7F1D1D)
                              : const Color(0xFFFEE2E2))
                          : (isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFEFF6FF)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isUnpaid ? '회비 미입금' : '$usagePercentage% 사용됨',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color:
                        isUnpaid
                            ? (isDark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFEF4444))
                            : AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent,
              minHeight: 8,
              backgroundColor:
                  isDark ? const Color(0xFF1E1E24) : const Color(0xFFF3F4F6),
              valueColor: AlwaysStoppedAnimation<Color>(
                usagePercentage > 85
                    ? (isDark
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFEF4444))
                    : AppColors.primary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          RichText(
            text: TextSpan(
              style: TextStyle(
                color:
                    isDark ? const Color(0xFF6B6B80) : const Color(0xFF9CA3AF),
                fontSize: 13,
              ),
              children: [
                TextSpan(
                  text:
                      '${_currencySymbol(baseCurrency)} ${totalSpent.toStringAsFixed(0)} ',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                TextSpan(
                  text:
                      '/ 걷은 공금: ${_currencySymbol(baseCurrency)} ${totalBudget.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Today Schedules Card Builder
  Widget _buildTodaySchedulesCard() {
    final today = DateTime.now();
    final todayStr =
        "${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}";
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Filter schedules
    final todaySchedules =
        widget.workspace.schedules
            .where(
              (item) =>
                  item.status == 'confirmed' &&
                  item.startAt.startsWith(todayStr),
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final bool isBeforeTrip =
        todayStr.compareTo(widget.workspace.trip.startDate) < 0;

    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFE5E7EB),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 16,
                    color: AppColors.textPrimary,
                  ),
                  SizedBox(width: 6),
                  Text(
                    '오늘의 일정 리스트',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              GestureDetector(
                onTap: () {
                  // Switch to Schedule Tab (index 1)
                  DefaultTabController.of(context).animateTo(1);
                },
                child: const Row(
                  children: [
                    Text(
                      '전체보기',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 14,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (todaySchedules.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color:
                      isDark
                          ? const Color(0xFF2A2A38)
                          : const Color(0xFFF3F4F6),
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    isBeforeTrip
                        ? Icons.flight_takeoff
                        : Icons.calendar_today_outlined,
                    size: 32,
                    color: Colors.grey.shade400,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isBeforeTrip ? '여행 시작 전입니다.' : '오늘 등록된 일정이 없습니다.',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isBeforeTrip
                        ? '설레는 첫 일정을 기대해 주세요!'
                        : '일정 탭에서 새로운 경로를 추가해 보세요!',
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: todaySchedules.length > 5 ? 5 : todaySchedules.length,
              itemBuilder: (context, index) {
                final item = todaySchedules[index];
                String timeStr = "시간 미정";
                try {
                  if (item.startAt.length >= 16) {
                    final parsed = DateTime.parse(item.startAt);
                    timeStr =
                        "${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}";
                    if (timeStr == "00:00") timeStr = "시간 미정";
                  }
                } catch (_) {}

                final place = _placeFor(item);
                String? placeImageUrl;
                if (place != null) {
                  final memo = place.memo;
                  String rawCover = '';
                  if (memo.startsWith('[coverImage:')) {
                    final match = RegExp(
                      r'^\[coverImage:\s*([^\]]+)\]',
                    ).firstMatch(memo);
                    if (match != null && match.groupCount >= 1) {
                      rawCover = match.group(1) ?? '';
                    }
                  }

                  if (rawCover.isNotEmpty) {
                    if (rawCover.startsWith('http') ||
                        rawCover.startsWith('file://')) {
                      placeImageUrl = rawCover;
                    } else if (rawCover.startsWith('/')) {
                      final pathOnly = rawCover.replaceFirst(
                        '/api/places/photo?name=',
                        '',
                      );
                      placeImageUrl =
                          'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=$pathOnly';
                    } else {
                      placeImageUrl = Supabase.instance.client.storage
                          .from('trip-assets')
                          .getPublicUrl(rawCover);
                    }
                  } else {
                    placeImageUrl =
                        'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=${Uri.encodeComponent(place.name)}';
                  }
                }

                // Day count calculation
                int dayNum = 1;
                try {
                  final start = DateTime.parse(widget.workspace.trip.startDate);
                  final current = DateTime.parse(item.startAt.substring(0, 10));
                  dayNum = current.difference(start).inDays + 1;
                } catch (_) {}

                final categorySuffix =
                    place != null
                        ? ' (${_categoryLabelKo(place.category)})'
                        : '';

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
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
                              : const Color(0xFFF3F4F6),
                    ),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 60,
                          height: 60,
                          color:
                              isDark ? const Color(0xFF161619) : Colors.white,
                          child:
                              placeImageUrl != null
                                  ? Image.network(
                                    placeImageUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) {
                                      return _buildPlaceIconPlaceholder(
                                        place?.category,
                                      );
                                    },
                                  )
                                  : _buildPlaceIconPlaceholder(place?.category),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'DAY $dayNum • $timeStr',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${item.title}$categorySuffix',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  String _categoryLabelKo(String category) {
    switch (category.toLowerCase()) {
      case 'airport':
        return '공항';
      case 'accommodation':
      case 'hotel':
        return '숙소';
      case 'restaurant':
      case 'food':
        return '식당';
      case 'cafe':
        return '카페';
      case 'landmark':
      case 'sightseeing':
        return '관광지';
      case 'shopping':
        return '쇼핑';
      case 'transport':
        return '교통';
      default:
        return '기타';
    }
  }

  Widget _buildPlaceIconPlaceholder(String? category) {
    IconData iconData = Icons.place_outlined;
    if (category != null) {
      switch (category.toLowerCase()) {
        case 'food':
        case 'restaurant':
          iconData = Icons.restaurant_outlined;
          break;
        case 'cafe':
          iconData = Icons.local_cafe_outlined;
          break;
        case 'sightseeing':
        case 'landmark':
          iconData = Icons.camera_alt_outlined;
          break;
        case 'hotel':
        case 'accommodation':
          iconData = Icons.hotel_outlined;
          break;
        case 'transport':
          iconData = Icons.directions_bus_filled_outlined;
          break;
        default:
          iconData = Icons.place_outlined;
      }
    }
    return Center(
      child: Icon(
        iconData,
        color: AppColors.textSecondary.withOpacity(0.5),
        size: 20,
      ),
    );
  }

  // Weather descriptions helper
  _WeatherDesc _getWeatherDesc(int? code) {
    if (code == null) {
      return _WeatherDesc(
        text: "알 수 없음",
        icon: Icons.help_outline,
        color: Colors.grey,
      );
    }
    if (code == 0) {
      return _WeatherDesc(
        text: "맑음",
        icon: Icons.wb_sunny,
        color: Colors.orangeAccent,
      );
    }
    if (code >= 1 && code <= 3) {
      return _WeatherDesc(
        text: "구름 조금",
        icon: Icons.wb_cloudy_outlined,
        color: Colors.amber,
      );
    }
    if (code == 45 || code == 48) {
      return _WeatherDesc(
        text: "안개",
        icon: Icons.filter_drama_outlined,
        color: Colors.blueGrey,
      );
    }
    if (code >= 51 && code <= 55) {
      return _WeatherDesc(
        text: "이슬비",
        icon: Icons.opacity,
        color: Colors.blueAccent,
      );
    }
    if (code >= 61 && code <= 65) {
      return _WeatherDesc(text: "비", icon: Icons.umbrella, color: Colors.blue);
    }
    if (code >= 71 && code <= 75) {
      return _WeatherDesc(
        text: "눈",
        icon: Icons.ac_unit,
        color: Colors.lightBlueAccent,
      );
    }
    if (code >= 80 && code <= 82) {
      return _WeatherDesc(
        text: "소나기",
        icon: Icons.grain,
        color: Colors.blueAccent,
      );
    }
    if (code == 95) {
      return _WeatherDesc(
        text: "천둥번개",
        icon: Icons.thunderstorm,
        color: Colors.redAccent,
      );
    }
    return _WeatherDesc(text: "흐림", icon: Icons.cloud, color: Colors.grey);
  }
}

class _WeatherDesc {
  final String text;
  final IconData icon;
  final Color color;

  _WeatherDesc({required this.text, required this.icon, required this.color});
}

// getAvatarUrl helper imported from avatar_helper.dart

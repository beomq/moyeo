import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../data/models/trip_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/di/injection_container.dart';
import '../../../data/repositories/trip_repository.dart';
import '../viewmodels/trip_workspace_viewmodel.dart';
import '../../common_widgets/custom_dropdown.dart';

class TripScheduleDetailScreen extends ConsumerStatefulWidget {
  final String tripId;
  final String scheduleId;

  const TripScheduleDetailScreen({
    super.key,
    required this.tripId,
    required this.scheduleId,
  });

  @override
  ConsumerState<TripScheduleDetailScreen> createState() =>
      _TripScheduleDetailScreenState();
}

class _DetailScheduleMeta {
  final String memo;
  final List<Map<String, dynamic>> links;
  _DetailScheduleMeta({required this.memo, required this.links});
}

_DetailScheduleMeta _parseDetailDescription(String description) {
  try {
    if (description.startsWith('{') && description.endsWith('}')) {
      final parsed = jsonDecode(description) as Map<String, dynamic>;
      final rawLinks = parsed['links'] as List<dynamic>? ?? [];
      final links =
          rawLinks.map((l) => Map<String, dynamic>.from(l as Map)).toList();
      return _DetailScheduleMeta(
        memo: parsed['memo'] as String? ?? '',
        links: links,
      );
    }
  } catch (_) {}
  return _DetailScheduleMeta(memo: description, links: []);
}

class _TripScheduleDetailScreenState
    extends ConsumerState<TripScheduleDetailScreen> {
  String? _currentUserId;
  late bool _isWishlist;

  // Premium UI Local States
  double _averageRating = 0.0;
  int _ratingsCount = 0;
  int _myRating = 0;
  bool _isLoadingRatings = false;
  bool _uploadingPhoto = false;
  String _photoUploadProgress = '';
  Place? _lastLoadedPlace;
  List<Map<String, dynamic>> _detailedRatings = [];

  @override
  void initState() {
    super.initState();
    _currentUserId = Supabase.instance.client.auth.currentUser?.id;
    // 사진 포함 워크스페이스 로드 보장 (일정 목록에서 includePhotos=false로 캐시된 경우 대비)
    Future.microtask(() {
      if (mounted) {
        ref
            .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
            .loadWorkspace(widget.tripId, includePhotos: true);
      }
    });
  }

  Future<void> _loadPlaceDetails(Place place) async {
    if (_lastLoadedPlace == place) return;
    _lastLoadedPlace = place;

    // Load Ratings
    _loadRatings(place.id);
  }

  String _getPlaceCoverPath(Place place) {
    final memo = place.memo;
    if (memo.startsWith('[coverImage:')) {
      final match = RegExp(r'^\[coverImage:\s*([^\]]+)\]').firstMatch(memo);
      if (match != null && match.groupCount >= 1) {
        return match.group(1) ?? '';
      }
    }
    return '';
  }

  Future<void> _loadRatings(String placeId) async {
    final client = Supabase.instance.client;
    if (_currentUserId == null) return;

    setState(() => _isLoadingRatings = true);
    try {
      final data = await client
          .from('place_ratings')
          .select('user_id, rating, profiles(name, avatar_url)')
          .eq('place_id', placeId);

      double sum = 0;
      final count = data.length;
      int myRating = 0;
      final List<Map<String, dynamic>> detailedRatings = [];

      for (final row in data) {
        final val = row['rating'] as int? ?? 0;
        sum += val;
        final uId = row['user_id'] as String? ?? '';
        if (uId == _currentUserId) {
          myRating = val;
        }

        final profilesMap = row['profiles'] as Map<String, dynamic>?;
        final name = profilesMap?['name'] as String? ?? '동행자';
        final avatarUrl = profilesMap?['avatar_url'] as String? ?? '';

        detailedRatings.add({
          'userId': uId,
          'rating': val,
          'name': name,
          'avatarUrl': avatarUrl,
        });
      }

      setState(() {
        _averageRating = count > 0 ? sum / count : 0.0;
        _ratingsCount = count;
        _myRating = myRating;
        _detailedRatings = detailedRatings;
      });
    } catch (e) {
      debugPrint('평점 로드 실패: $e');
    } finally {
      setState(() => _isLoadingRatings = false);
    }
  }

  // Format Schedule Date & Time
  Map<String, String> _formatScheduleDateTime(ScheduleItem schedule) {
    if (schedule.startAt.length < 10) {
      return {'dateStr': '날짜 미정', 'timeStr': '시간 미정'};
    }

    try {
      final datePart = schedule.startAt.substring(0, 10);
      final start = DateTime.parse(datePart);
      final yyyy = start.year;
      final mm = start.month.toString().padLeft(2, '0');
      final dd = start.day.toString().padLeft(2, '0');
      final days = ["일", "월", "화", "수", "목", "금", "토"];
      final dayOfWeek = days[start.weekday % 7];

      final dateStr = "$yyyy.$mm.$dd ($dayOfWeek)";

      if (schedule.startAt.length < 16) {
        return {'dateStr': dateStr, 'timeStr': '시간 미정'};
      }

      final startTimeStr = schedule.startAt.substring(11, 16);
      if (startTimeStr == '00:00') {
        return {'dateStr': dateStr, 'timeStr': '시간 미정'};
      }

      return {'dateStr': dateStr, 'timeStr': startTimeStr};
    } catch (_) {
      return {'dateStr': '날짜 형식 오류', 'timeStr': ''};
    }
  }

  String _currencySymbol(String currency) {
    return currency == "JPY"
        ? "¥"
        : currency == "USD"
        ? "\$"
        : "₩";
  }

  String _getCategoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'food':
        return '🍔';
      case 'hotel':
      case 'lodging':
        return '🏨';
      case 'sightseeing':
      case 'attraction':
        return '🏰';
      case 'shopping':
        return '🛍️';
      case 'transport':
      case 'flight':
        return '✈️';
      default:
        return '📍';
    }
  }

  // Handle Edit Schedule
  void _showEditScheduleSheet(ScheduleItem item, List<Place> places) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final meta = _parseDetailDescription(item.description);
    final titleController = TextEditingController(text: item.title);
    final descController = TextEditingController(text: meta.memo);
    String? selectedPlaceId = item.placeId;
    TimeOfDay? pickedTime;
    String dayStr = item.startAt.substring(0, 10);
    String originalTime =
        item.startAt.length >= 16 ? item.startAt.substring(11, 16) : "00:00";
    String timeDisplay = originalTime;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setModalState) => Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    MediaQuery.of(context).viewInsets.bottom + 20,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 42,
                            height: 4,
                            decoration: BoxDecoration(
                              color:
                                  isDark
                                      ? const Color(0xFF3E3E4A)
                                      : const Color(0xFFD1D5DB),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '일정 정보 수정',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: colors.textPrimary,
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                color:
                                    isDark
                                        ? Colors.grey.shade600
                                        : Colors.grey.shade400,
                              ),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: titleController,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            labelText: '일정 제목 *',
                            labelStyle: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                            filled: true,
                            fillColor:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade50,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color:
                                    isDark
                                        ? const Color(0xFF2E2E38)
                                        : Colors.grey.shade200,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: AppColors.primary,
                                width: 1.8,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: descController,
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            labelText: '설명',
                            labelStyle: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                            filled: true,
                            fillColor:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade50,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color:
                                    isDark
                                        ? const Color(0xFF2E2E38)
                                        : Colors.grey.shade200,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: AppColors.primary,
                                width: 1.8,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        CustomDropdownFormField<String?>(
                          value: selectedPlaceId,
                          decoration: InputDecoration(
                            labelText: '연동할 장소 선택',
                            labelStyle: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                            filled: true,
                            fillColor:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade50,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color:
                                    isDark
                                        ? const Color(0xFF2E2E38)
                                        : Colors.grey.shade200,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: AppColors.primary,
                                width: 1.8,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text(
                                '선택 안 함',
                                style: TextStyle(fontWeight: FontWeight.normal),
                              ),
                            ),
                            ...places.map(
                              (p) => DropdownMenuItem<String?>(
                                value: p.id,
                                child: Text(
                                  p.name,
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                              ),
                            ),
                          ],
                          onChanged: (val) {
                            setModalState(() {
                              selectedPlaceId = val;
                              if (val != null &&
                                  titleController.text.trim().isEmpty) {
                                final matched = places.firstWhere(
                                  (p) => p.id == val,
                                );
                                titleController.text = matched.name;
                              }
                            });
                          },
                        ),
                        const SizedBox(height: 14),
                        InkWell(
                          onTap: () async {
                            final time = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.now(),
                              builder: (context, child) {
                                return Theme(
                                  data: Theme.of(context).copyWith(
                                    colorScheme: ColorScheme.light(
                                      primary: AppColors.primary,
                                      onPrimary: Colors.white,
                                      onSurface: colors.textPrimary,
                                      surface: colors.surface,
                                    ),
                                  ),
                                  child: child!,
                                );
                              },
                            );
                            if (time != null) {
                              setModalState(() {
                                pickedTime = time;
                                timeDisplay =
                                    "${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}";
                              });
                            }
                          },
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  isDark
                                      ? const Color(0xFF1E1E24)
                                      : Colors.grey.shade50,
                              border: Border.all(
                                color:
                                    isDark
                                        ? const Color(0xFF2E2E38)
                                        : Colors.grey.shade200,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  timeDisplay,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: AppColors.primary,
                                  ),
                                ),
                                const Icon(
                                  Icons.access_time_rounded,
                                  color: AppColors.primary,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () async {
                            if (titleController.text.trim().isEmpty) return;
                            String formattedTime = originalTime;
                            if (pickedTime != null) {
                              formattedTime =
                                  "${pickedTime!.hour.toString().padLeft(2, '0')}:${pickedTime!.minute.toString().padLeft(2, '0')}";
                            }
                            Navigator.pop(context);

                            // Serialize new description (keep original links, update memo)
                            final newPackedDesc = jsonEncode({
                              'memo': descController.text.trim(),
                              'links': meta.links,
                            });

                            await _updateSchedule(
                              id: item.id,
                              title: titleController.text.trim(),
                              timeStr: formattedTime,
                              description: newPackedDesc,
                              dayStr: dayStr,
                              placeId: selectedPlaceId,
                            );
                          },
                          child: const Text(
                            '저장하기',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
          ),
    );
  }

  // Update Schedule API
  Future<void> _updateSchedule({
    required String id,
    required String title,
    required String timeStr,
    required String description,
    required String dayStr,
    required String? placeId,
  }) async {
    final client = Supabase.instance.client;
    final startAt = "$dayStr $timeStr:00";

    try {
      await client
          .from('schedules')
          .update({
            'title': title,
            'description': description,
            'start_at': startAt,
            'end_at': startAt,
            'place_id': placeId,
          })
          .eq('id', id);

      await ref
          .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
          .loadWorkspace(widget.tripId);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('일정이 성공적으로 수정되었습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('일정 수정 실패: $e')));
      }
    }
  }

  // Premium Add Link Sheet
  void _showAddLinkSheet(ScheduleItem item) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final urlController = TextEditingController();
    final commentController = TextEditingController();
    String selectedType = 'youtube';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setModalState) => Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    MediaQuery.of(context).viewInsets.bottom + 20,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 42,
                            height: 4,
                            decoration: BoxDecoration(
                              color:
                                  isDark
                                      ? const Color(0xFF3E3E4A)
                                      : const Color(0xFFD1D5DB),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '공유 링크 추가',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: const Text('유튜브'),
                                selected: selectedType == 'youtube',
                                onSelected: (val) {
                                  if (val) {
                                    setModalState(
                                      () => selectedType = 'youtube',
                                    );
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ChoiceChip(
                                label: const Text('블로그'),
                                selected: selectedType == 'blog',
                                onSelected: (val) {
                                  if (val) {
                                    setModalState(() => selectedType = 'blog');
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: urlController,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                          ),
                          decoration: InputDecoration(
                            labelText: '링크 URL *',
                            labelStyle: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                            hintText: 'https://...',
                            hintStyle: TextStyle(color: colors.textLight),
                            filled: true,
                            fillColor:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade50,
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color:
                                    isDark
                                        ? const Color(0xFF2E2E38)
                                        : Colors.grey.shade200,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: AppColors.primary,
                                width: 1.8,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: commentController,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                          ),
                          decoration: InputDecoration(
                            labelText: '링크 설명 (선택 사항)',
                            labelStyle: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                            filled: true,
                            fillColor:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade50,
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color:
                                    isDark
                                        ? const Color(0xFF2E2E38)
                                        : Colors.grey.shade200,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: AppColors.primary,
                                width: 1.8,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () async {
                            final url = urlController.text.trim();
                            if (url.isEmpty) return;

                            final fullUrl =
                                url.startsWith('http') ? url : 'https://$url';
                            final comment = commentController.text.trim();

                            Navigator.pop(context);

                            final meta = _parseDetailDescription(
                              item.description,
                            );
                            final List<Map<String, dynamic>> updatedLinks =
                                List.from(meta.links);
                            updatedLinks.add({
                              'type': selectedType,
                              'url': fullUrl,
                              if (comment.isNotEmpty) 'comment': comment,
                            });

                            final newPackedDesc = jsonEncode({
                              'memo': meta.memo,
                              'links': updatedLinks,
                            });

                            await _updateSchedule(
                              id: item.id,
                              title: item.title,
                              timeStr:
                                  item.startAt.length >= 16
                                      ? item.startAt.substring(11, 16)
                                      : "00:00",
                              description: newPackedDesc,
                              dayStr: item.startAt.substring(0, 10),
                              placeId: item.placeId,
                            );
                          },
                          child: const Text(
                            '링크 추가',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
          ),
    );
  }

  // Remove Share Link
  Future<void> _removeLink(ScheduleItem item, int index) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('링크 삭제 🔗'),
            content: const Text('이 공유 링크를 삭제하시겠습니까?'),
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
      final meta = _parseDetailDescription(item.description);
      final List<Map<String, dynamic>> updatedLinks = List.from(meta.links);
      if (index >= 0 && index < updatedLinks.length) {
        updatedLinks.removeAt(index);
      }

      final newPackedDesc = jsonEncode({
        'memo': meta.memo,
        'links': updatedLinks,
      });

      await _updateSchedule(
        id: item.id,
        title: item.title,
        timeStr:
            item.startAt.length >= 16
                ? item.startAt.substring(11, 16)
                : "00:00",
        description: newPackedDesc,
        dayStr: item.startAt.substring(0, 10),
        placeId: item.placeId,
      );
    }
  }

  // Premium Add Expense Sheet
  void _showAddExpenseSheet(ScheduleItem item, TripWorkspace workspace) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleController = TextEditingController(text: item.title);
    final amountController = TextEditingController();
    final fxRateController = TextEditingController(text: '1.0');
    final noteController = TextEditingController();
    String selectedCurrency = workspace.trip.baseCurrency;
    bool isShared = true;
    List<String> selectedSplitMembers =
        workspace.members.map((m) => m.id).toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setModalState) => Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    MediaQuery.of(context).viewInsets.bottom + 20,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 42,
                            height: 4,
                            decoration: BoxDecoration(
                              color:
                                  isDark
                                      ? const Color(0xFF3E3E4A)
                                      : const Color(0xFFD1D5DB),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '연동 경비 추가',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: titleController,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: InputDecoration(
                            labelText: '내역 제목 *',
                            labelStyle: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                            filled: true,
                            fillColor:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade50,
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color:
                                    isDark
                                        ? const Color(0xFF2E2E38)
                                        : Colors.grey.shade200,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: AppColors.primary,
                                width: 1.8,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: amountController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  labelText: '금액 *',
                                  labelStyle: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 13,
                                  ),
                                  filled: true,
                                  fillColor:
                                      isDark
                                          ? const Color(0xFF1E1E24)
                                          : Colors.grey.shade50,
                                  enabledBorder: OutlineInputBorder(
                                    borderSide: BorderSide(
                                      color:
                                          isDark
                                              ? const Color(0xFF2E2E38)
                                              : Colors.grey.shade200,
                                      width: 1.5,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderSide: const BorderSide(
                                      color: AppColors.primary,
                                      width: 1.8,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 1,
                              child: CustomDropdownFormField<String>(
                                value: selectedCurrency,
                                decoration: InputDecoration(
                                  labelText: '통화',
                                  labelStyle: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 13,
                                  ),
                                  filled: true,
                                  fillColor:
                                      isDark
                                          ? const Color(0xFF1E1E24)
                                          : Colors.grey.shade50,
                                  enabledBorder: OutlineInputBorder(
                                    borderSide: BorderSide(
                                      color:
                                          isDark
                                              ? const Color(0xFF2E2E38)
                                              : Colors.grey.shade200,
                                      width: 1.5,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderSide: const BorderSide(
                                      color: AppColors.primary,
                                      width: 1.8,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                items:
                                    [
                                          'KRW',
                                          'JPY',
                                          'USD',
                                          'EUR',
                                          'CNY',
                                          'TWD',
                                          'THB',
                                        ]
                                        .map(
                                          (c) => DropdownMenuItem(
                                            value: c,
                                            child: Text(
                                              c,
                                              style: TextStyle(
                                                color: colors.textPrimary,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setModalState(() {
                                      selectedCurrency = val;
                                      if (val == workspace.trip.baseCurrency) {
                                        fxRateController.text = "1.0";
                                      } else {
                                        if (val == "JPY") {
                                          fxRateController.text = "9.0";
                                        } else if (val == "USD") {
                                          fxRateController.text = "1350.0";
                                        } else if (val == "EUR") {
                                          fxRateController.text = "1450.0";
                                        } else {
                                          fxRateController.text = "1.0";
                                        }
                                      }
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (selectedCurrency !=
                            workspace.trip.baseCurrency) ...[
                          TextField(
                            controller: fxRateController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              labelText: '원화 환산 환율 (1 $selectedCurrency = ? 원)',
                              labelStyle: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 13,
                              ),
                              filled: true,
                              fillColor:
                                  isDark
                                      ? const Color(0xFF1E1E24)
                                      : Colors.grey.shade50,
                              enabledBorder: OutlineInputBorder(
                                borderSide: BorderSide(
                                  color:
                                      isDark
                                          ? const Color(0xFF2E2E38)
                                          : Colors.grey.shade200,
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderSide: const BorderSide(
                                  color: AppColors.primary,
                                  width: 1.8,
                                ),
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: const Text('공금에서 지출'),
                                selected: isShared,
                                onSelected:
                                    (val) =>
                                        setModalState(() => isShared = val),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ChoiceChip(
                                label: const Text('개인 정산 지출'),
                                selected: !isShared,
                                onSelected:
                                    (val) =>
                                        setModalState(() => isShared = !val),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '정산 대상 멤버 선택',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 120),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color:
                                  isDark
                                      ? const Color(0xFF2E2E38)
                                      : Colors.grey.shade200,
                            ),
                            borderRadius: BorderRadius.circular(16),
                            color:
                                isDark ? const Color(0xFF1E1E24) : Colors.white,
                          ),
                          child: ListView(
                            shrinkWrap: true,
                            children:
                                workspace.members.map((m) {
                                  final isChecked = selectedSplitMembers
                                      .contains(m.id);
                                  return CheckboxListTile(
                                    title: Text(
                                      m.name,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    value: isChecked,
                                    dense: true,
                                    activeColor: AppColors.primary,
                                    checkColor: Colors.white,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    onChanged: (val) {
                                      setModalState(() {
                                        if (val == true) {
                                          selectedSplitMembers.add(m.id);
                                        } else {
                                          selectedSplitMembers.remove(m.id);
                                        }
                                      });
                                    },
                                  );
                                }).toList(),
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () async {
                            if (titleController.text.trim().isEmpty) return;
                            final amount =
                                double.tryParse(amountController.text) ?? 0.0;
                            if (amount <= 0) return;
                            final fx =
                                double.tryParse(fxRateController.text) ?? 1.0;

                            Navigator.pop(context);

                            final client = Supabase.instance.client;
                            final amountBase = amount * fx;

                            try {
                              await client.from('expenses').insert({
                                'trip_id': workspace.trip.id,
                                'schedule_id': item.id,
                                'title': titleController.text.trim(),
                                'total_amount': amount,
                                'currency': selectedCurrency,
                                'fx_rate': fx,
                                'amount_base': amountBase,
                                'paid_by':
                                    _currentUserId ??
                                    workspace.members.first.id,
                                'payer_type':
                                    isShared ? 'shared' : 'individual',
                                'is_deposit': false,
                                'split_members': selectedSplitMembers,
                                'note': noteController.text.trim(),
                                'split_type': 'equal',
                                'pay_method': 'cash',
                                'expense_date':
                                    DateTime.now().toIso8601String(),
                                'created_by': _currentUserId,
                              });

                              await ref
                                  .read(
                                    tripWorkspaceViewModelProvider(
                                      workspace.trip.id,
                                    ).notifier,
                                  )
                                  .loadWorkspace(workspace.trip.id);
                            } catch (e) {
                              if (mounted) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(content: Text('경비 추가 실패: $e')),
                                );
                              }
                            }
                          },
                          child: const Text(
                            '경비 등록',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
          ),
    );
  }

  // Premium Photo Upload Handlers
  Future<void> _uploadPhotos(ScheduleItem item) async {
    final picker = ImagePicker();
    final List<XFile> images = await picker.pickMultiImage(imageQuality: 85);
    if (images.isEmpty) return;

    setState(() {
      _uploadingPhoto = true;
      _photoUploadProgress = '0 / ${images.length} 업로드 준비 중...';
    });

    try {
      final tripRepo = sl<TripRepository>();
      for (int i = 0; i < images.length; i++) {
        final image = images[i];
        final file = File(image.path);

        setState(() {
          _photoUploadProgress =
              '${i + 1} / ${images.length} 이미지 변환 및 업로드 중...';
        });

        final result = await tripRepo.uploadPhoto(
          tripId: widget.tripId,
          file: file,
          scheduleId: item.id,
        );

        result.when(
          success: (_) {},
          failure: (error) {
            throw error;
          },
        );
      }

      await ref
          .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
          .loadWorkspace(widget.tripId);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('사진이 성공적으로 업로드되었습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('사진 업로드 실패: $e')));
      }
    } finally {
      setState(() {
        _uploadingPhoto = false;
        _photoUploadProgress = '';
      });
    }
  }

  // Place Cover Image Upload Handler
  Future<void> _uploadPlaceCoverImage(Place place) async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (image == null) return;

    final client = Supabase.instance.client;
    setState(() => _uploadingPhoto = true);

    try {
      final file = File(image.path);
      final fileExt = image.path.split('.').last;
      final path =
          'trips/${widget.tripId}/places/${place.id}/${DateTime.now().millisecondsSinceEpoch}.$fileExt';

      await client.storage.from('trip-assets').upload(path, file);

      // Memo 필드에 [coverImage: path] 삽입
      String originalMemo = place.memo;
      String newMemo = '';
      if (originalMemo.startsWith('[coverImage:')) {
        newMemo = originalMemo.replaceFirst(
          RegExp(r'^\[coverImage:[^\]]+\]\s*'),
          '[coverImage: $path]\n',
        );
      } else {
        newMemo = '[coverImage: $path]\n$originalMemo';
      }

      await client.from('places').update({'memo': newMemo}).eq('id', place.id);

      // 리프레시
      await ref
          .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
          .loadWorkspace(widget.tripId);

      _loadPlaceDetails(place.copyWith(memo: newMemo));

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('장소 대표 이미지가 업로드되었습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('대표 이미지 업로드 실패: $e')));
      }
    } finally {
      setState(() => _uploadingPhoto = false);
    }
  }

  // Place Rating Upsert Handler
  Future<void> _saveRating(String placeId, int stars) async {
    final client = Supabase.instance.client;
    if (_currentUserId == null) return;

    try {
      await client.from('place_ratings').upsert({
        'place_id': placeId,
        'user_id': _currentUserId!,
        'rating': stars,
      });

      _loadRatings(placeId);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('장소에 평점 $stars점을 매겼습니다!')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('평점 저장 실패: $e')));
      }
    }
  }

  // Delete Schedule
  Future<void> _deleteSchedule(String id) async {
    final client = Supabase.instance.client;
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('일정 삭제'),
            content: const Text('정말로 이 일정을 삭제하시겠습니까?\n삭제 후 복구할 수 없습니다.'),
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
        await client.from('schedules').delete().eq('id', id);
        await ref
            .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
            .loadWorkspace(widget.tripId);

        if (mounted) {
          context.pop(); // Back to schedules list
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('일정이 삭제되었습니다.')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('일정 삭제 실패: $e')));
        }
      }
    }
  }

  // Handle Wishlist Vote
  Future<void> _voteOnWishlist(String scheduleId, bool vote) async {
    final client = Supabase.instance.client;
    if (_currentUserId == null) return;

    try {
      // Check if already voted
      final existing =
          await client
              .from('schedule_votes')
              .select('id')
              .eq('schedule_id', scheduleId)
              .eq('user_id', _currentUserId!)
              .maybeSingle();

      if (existing != null) {
        // Update vote
        await client
            .from('schedule_votes')
            .update({'vote': vote})
            .eq('id', existing['id']);
      } else {
        // Insert new vote
        await client.from('schedule_votes').insert({
          'trip_id': widget.tripId,
          'schedule_id': scheduleId,
          'user_id': _currentUserId!,
          'vote': vote,
        });
      }

      await ref
          .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
          .loadWorkspace(widget.tripId);

      setState(() {
        // Vote state synced
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('투표 처리 실패: $e')));
      }
    }
  }

  List<String> _getTripDates(String startStr, String endStr) {
    try {
      final start = DateTime.parse(startStr.substring(0, 10));
      final end = DateTime.parse(endStr.substring(0, 10));
      final dates = <String>[];
      var current = start;
      while (!current.isAfter(end)) {
        dates.add(current.toIso8601String().substring(0, 10));
        current = current.add(const Duration(days: 1));
      }
      return dates;
    } catch (_) {
      return [startStr.substring(0, 10)];
    }
  }

  Future<void> _confirmWishlistToSchedule(
    String scheduleId,
    String dateStr,
    String timeStr,
    TripWorkspace workspace,
  ) async {
    final client = Supabase.instance.client;
    final startAt = "$dateStr ${timeStr.isEmpty ? '00:00' : timeStr}:00+09:00";

    final confirmedSchedules =
        workspace.schedules
            .where(
              (s) => s.status == 'confirmed' && s.startAt.startsWith(dateStr),
            )
            .toList();
    final nextOrder =
        confirmedSchedules.isEmpty ? 1 : confirmedSchedules.length + 1;

    try {
      await client
          .from('schedules')
          .update({
            'status': 'confirmed',
            'start_at': startAt,
            'end_at': startAt,
            'sort_order': nextOrder,
          })
          .eq('id', scheduleId);

      await ref
          .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
          .loadWorkspace(widget.tripId);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('일정이 성공적으로 확정되었습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('일정 확정 실패: $e')));
      }
    }
  }

  void _showConfirmWishlistBottomSheet(
    ScheduleItem schedule,
    TripWorkspace workspace,
  ) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dates = _getTripDates(
      workspace.trip.startDate,
      workspace.trip.endDate,
    );
    String selectedDate = dates.first;
    TimeOfDay? pickedTime;
    String timeDisplay = "시간 미정 (00:00)";

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setModalState) => Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    MediaQuery.of(context).viewInsets.bottom + 20,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color:
                                isDark
                                    ? const Color(0xFF3E3E4A)
                                    : const Color(0xFFD1D5DB),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '일정으로 확정하기 📅',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      CustomDropdownFormField<String>(
                        value: selectedDate,
                        decoration: InputDecoration(
                          labelText: '확정할 날짜 선택',
                          labelStyle: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                          filled: true,
                          fillColor:
                              isDark
                                  ? const Color(0xFF1E1E24)
                                  : Colors.grey.shade50,
                          enabledBorder: OutlineInputBorder(
                            borderSide: BorderSide(
                              color:
                                  isDark
                                      ? const Color(0xFF2E2E38)
                                      : Colors.grey.shade200,
                              width: 1.5,
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        items:
                            dates
                                .map(
                                  (d) => DropdownMenuItem(
                                    value: d,
                                    child: Text(
                                      d,
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() => selectedDate = val);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      InkWell(
                        onTap: () async {
                          final time = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay.now(),
                            builder: (context, child) {
                              return Theme(
                                data: Theme.of(context).copyWith(
                                  colorScheme: ColorScheme.light(
                                    primary: AppColors.primary,
                                    onPrimary: Colors.white,
                                    onSurface: colors.textPrimary,
                                    surface: colors.surface,
                                  ),
                                ),
                                child: child!,
                              );
                            },
                          );
                          if (time != null) {
                            setModalState(() {
                              pickedTime = time;
                              timeDisplay =
                                  "${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}";
                            });
                          }
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 16,
                          ),
                          decoration: BoxDecoration(
                            color:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade50,
                            border: Border.all(
                              color:
                                  isDark
                                      ? const Color(0xFF2E2E38)
                                      : Colors.grey.shade200,
                              width: 1.5,
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                timeDisplay,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: AppColors.primary,
                                ),
                              ),
                              const Icon(
                                Icons.access_time_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 50),
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          Navigator.pop(context);
                          final timeStr =
                              pickedTime != null
                                  ? "${pickedTime!.hour.toString().padLeft(2, '0')}:${pickedTime!.minute.toString().padLeft(2, '0')}"
                                  : "";
                          await _confirmWishlistToSchedule(
                            schedule.id,
                            selectedDate,
                            timeStr,
                            workspace,
                          );
                        },
                        child: const Text(
                          '확정 완료',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );

    return workspaceState.when(
      initial:
          () => const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          ),
      loading:
          () => const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          ),
      error: (msg) => Scaffold(body: Center(child: Text(msg))),
      success: (workspace) {
        // Find Schedule
        final schedule = workspace.schedules.firstWhere(
          (s) => s.id == widget.scheduleId,
          orElse:
              () => const ScheduleItem(
                id: '',
                tripId: '',
                title: '삭제된 일정',
                description: '',
                startAt: '',
                endAt: '',
                sortOrder: 0,
                createdBy: '',
                status: 'confirmed',
              ),
        );

        if (schedule.id.isEmpty) {
          return const Scaffold(
            body: Center(child: Text('일정을 찾을 수 없거나 삭제되었습니다.')),
          );
        }

        _isWishlist = schedule.status == 'wishlist';

        // Find associated Place
        final associatedPlace =
            schedule.placeId != null
                ? workspace.places
                    .where((p) => p.id == schedule.placeId)
                    .firstOrNull
                : null;

        // 비동기 세부 사항 (대표 이미지, 평점) 백그라운드 로드
        if (associatedPlace != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _loadPlaceDetails(associatedPlace);
          });
        }

        // Find associated Expenses
        final associatedExpenses =
            workspace.expenses
                .where((e) => e.scheduleId == schedule.id)
                .toList();

        // Calculate total expenses for this schedule
        final totalExpenseAmount = associatedExpenses.fold<double>(
          0.0,
          (sum, e) => sum + e.amountBase,
        );

        // Find votes if wishlist
        final votes =
            workspace.scheduleVotes
                .where((v) => v.scheduleId == schedule.id)
                .toList();
        final yesVotes = votes.where((v) => v.vote).length;
        final noVotes = votes.where((v) => !v.vote).length;

        // Find associated Photos
        final associatedPhotos =
            workspace.photos.where((p) => p.scheduleId == schedule.id).toList();
        final firstSchedulePhoto =
            associatedPhotos.isNotEmpty ? associatedPhotos.first : null;

        String? resolvedHeroImageUrl;
        if (firstSchedulePhoto != null) {
          resolvedHeroImageUrl =
              firstSchedulePhoto.displayUrl.isNotEmpty
                  ? firstSchedulePhoto.displayUrl
                  : firstSchedulePhoto.thumbnailUrl;
        } else {
          String rawCover = '';

          // 1. 일정 설명(schedule.description)에서 [coverImage: ...] 파싱 시도
          final scheduleDesc = schedule.description;
          if (scheduleDesc.startsWith('{') && scheduleDesc.endsWith('}')) {
            try {
              final parsed = jsonDecode(scheduleDesc);
              final memoStr = parsed['memo'] as String? ?? '';
              final match = RegExp(
                r'^\[coverImage:\s*([^\]]+)\]',
              ).firstMatch(memoStr);
              if (match != null) {
                rawCover = match.group(1) ?? '';
              }
            } catch (_) {}
          } else {
            final match = RegExp(
              r'^\[coverImage:\s*([^\]]+)\]',
            ).firstMatch(scheduleDesc);
            if (match != null) {
              rawCover = match.group(1) ?? '';
            }
          }

          // 2. 일정에 coverImage가 없다면 associatedPlace.memo에서 파싱 시도
          if (rawCover.isEmpty && associatedPlace != null) {
            rawCover = _getPlaceCoverPath(associatedPlace);
          }

          if (rawCover.isNotEmpty) {
            if (rawCover.startsWith('http') || rawCover.startsWith('file://')) {
              resolvedHeroImageUrl = rawCover;
            } else if (rawCover.startsWith('/')) {
              final pathOnly = rawCover.replaceFirst(
                '/api/places/photo?name=',
                '',
              );
              resolvedHeroImageUrl =
                  'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=$pathOnly';
            } else {
              resolvedHeroImageUrl = Supabase.instance.client.storage
                  .from('trip-assets')
                  .getPublicUrl(rawCover);
            }
          } else if (associatedPlace != null) {
            // 3. 구글 플레이스 사진 fallback
            resolvedHeroImageUrl =
                'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=${Uri.encodeComponent(associatedPlace.name)}';
          }
        }
        final heroImageUrl = resolvedHeroImageUrl;

        // User role check
        final userMember = workspace.members.firstWhere(
          (m) => m.id == _currentUserId,
          orElse:
              () => TripMember(
                id: _currentUserId ?? '',
                name: '사용자',
                role: 'viewer',
                status: 'accepted',
              ),
        );
        final isViewer = userMember.role == 'viewer';
        final bool canEditOrDelete =
            userMember.role == 'owner' || schedule.createdBy == _currentUserId;

        // Parse description details
        final meta = _parseDetailDescription(schedule.description);

        final dateTimeMap = _formatScheduleDateTime(schedule);
        final dateStr = dateTimeMap['dateStr'] ?? '';
        final timeStr = dateTimeMap['timeStr'] ?? '';
        final colors = AppColors.of(context);
        final isDark = Theme.of(context).brightness == Brightness.dark;

        return Scaffold(
          backgroundColor: colors.background,
          body: CustomScrollView(
            slivers: [
              // Sliver AppBar with Place Cover Image (Hero Image)
              SliverAppBar(
                expandedHeight: heroImageUrl != null ? 240.0 : 120.0,
                floating: false,
                pinned: true,
                backgroundColor: AppColors.primary,
                elevation: 0,
                scrolledUnderElevation: 0,
                iconTheme: const IconThemeData(color: Colors.white),
                actions: [
                  if (canEditOrDelete && !isViewer) ...[
                    IconButton(
                      icon: const Icon(Icons.edit_rounded, color: Colors.white),
                      onPressed:
                          () => _showEditScheduleSheet(
                            schedule,
                            workspace.places,
                          ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () => _deleteSchedule(schedule.id),
                    ),
                  ],
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      // 1. Cover Image or Default Brand Gradient
                      heroImageUrl != null
                          ? CachedNetworkImage(
                            imageUrl: heroImageUrl,
                            fit: BoxFit.cover,
                            placeholder:
                                (context, url) =>
                                    Container(color: Colors.grey.shade200),
                            errorWidget:
                                (context, url, error) => Container(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        AppColors.primary,
                                        AppColors.secondary,
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                  ),
                                ),
                          )
                          : Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  AppColors.primary,
                                  AppColors.secondary,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                          ),
                      // Gradient overlay for readability
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.black.withAlpha(120),
                              Colors.transparent,
                              Colors.black.withAlpha(80),
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                      ),
                      // Camera Icon Overlay to update cover image
                      if (associatedPlace != null &&
                          canEditOrDelete &&
                          !isViewer)
                        Positioned(
                          right: 16,
                          bottom: 16,
                          child: InkWell(
                            onTap:
                                () => _uploadPlaceCoverImage(associatedPlace),
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.black.withAlpha(120),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withAlpha(100),
                                  width: 1,
                                ),
                              ),
                              child:
                                  _uploadingPhoto
                                      ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2,
                                        ),
                                      )
                                      : const Icon(
                                        Icons.camera_alt_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Body Content List
              SliverList(
                delegate: SliverChildListDelegate([
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 20.0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. Info Card
                        Container(
                          padding: const EdgeInsets.all(20.0),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color:
                                  isDark
                                      ? const Color(0xFF1E1E24)
                                      : Colors.grey.shade100,
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          _isWishlist
                                              ? (isDark
                                                  ? const Color(0xFF332211)
                                                  : Colors.orange.shade50)
                                              : colors.primary.withValues(
                                                alpha: 0.1,
                                              ),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      _isWishlist ? '위시리스트' : '확정 일정',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color:
                                            _isWishlist
                                                ? (isDark
                                                    ? Colors.orange.shade300
                                                    : Colors.orange.shade800)
                                                : colors.primary,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    dateStr,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Text(
                                schedule.title,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: colors.textPrimary,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(
                                    Icons.access_time_rounded,
                                    size: 14,
                                    color:
                                        isDark
                                            ? const Color(0xFF6B6B80)
                                            : Colors.grey.shade400,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    timeStr.isEmpty ? '시간 미정' : timeStr,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              if (meta.memo.isNotEmpty) ...[
                                Divider(
                                  height: 28,
                                  thickness: 1,
                                  color:
                                      isDark ? const Color(0xFF2E2E38) : null,
                                ),
                                Text(
                                  meta.memo,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.textSecondary,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                              Divider(
                                height: 28,
                                thickness: 1,
                                color: isDark ? const Color(0xFF2E2E38) : null,
                              ),
                              Text(
                                '포털 및 추천 정보',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      onTap: () async {
                                        final query = Uri.encodeComponent(
                                          schedule.title,
                                        );
                                        final url = Uri.parse(
                                          'https://www.youtube.com/results?search_query=$query',
                                        );
                                        if (await canLaunchUrl(url)) {
                                          await launchUrl(
                                            url,
                                            mode:
                                                LaunchMode.externalApplication,
                                          );
                                        }
                                      },
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              isDark
                                                  ? const Color(0xFF2D1A1A)
                                                  : const Color(0xFFFFECEC),
                                          border: Border.all(
                                            color:
                                                isDark
                                                    ? const Color(0xFF4D1A1A)
                                                    : Colors.red.shade100,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: const Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.play_circle_fill_rounded,
                                              color: Colors.red,
                                              size: 16,
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              '유튜브 검색',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.red,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: InkWell(
                                      onTap: () async {
                                        final query = Uri.encodeComponent(
                                          schedule.title,
                                        );
                                        final url = Uri.parse(
                                          'https://search.naver.com/search.naver?query=$query',
                                        );
                                        if (await canLaunchUrl(url)) {
                                          await launchUrl(
                                            url,
                                            mode:
                                                LaunchMode.externalApplication,
                                          );
                                        }
                                      },
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              isDark
                                                  ? const Color(0xFF1A2D22)
                                                  : const Color(0xFFE8F9ED),
                                          border: Border.all(
                                            color:
                                                isDark
                                                    ? const Color(0xFF1D4D2F)
                                                    : Colors.green.shade100,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: const Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.search_rounded,
                                              color: Colors.green,
                                              size: 16,
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              '네이버 검색',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.green,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_isWishlist &&
                                  (schedule.createdBy == _currentUserId ||
                                      userMember.role == 'owner')) ...[
                                Divider(
                                  height: 28,
                                  thickness: 1,
                                  color:
                                      isDark ? const Color(0xFF2E2E38) : null,
                                ),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: colors.primary,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.calendar_month_rounded,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      '일정으로 확정',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                      ),
                                    ),
                                    onPressed:
                                        () => _showConfirmWishlistBottomSheet(
                                          schedule,
                                          workspace,
                                        ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 2. Wishlist Vote Card (Only for wishlist items)
                        if (_isWishlist) ...[
                          Container(
                            padding: const EdgeInsets.all(20.0),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color:
                                    isDark
                                        ? const Color(0xFF1E1E24)
                                        : Colors.grey.shade100,
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '일정 찬반 투표',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        children: [
                                          Text(
                                            '찬성',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color:
                                                  isDark
                                                      ? Colors.green.shade300
                                                      : Colors.green,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '$yesVotes 명',
                                            style: TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w900,
                                              color:
                                                  isDark
                                                      ? Colors.green.shade300
                                                      : Colors.green,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      width: 1.5,
                                      height: 40,
                                      color:
                                          isDark
                                              ? const Color(0xFF2E2E38)
                                              : Colors.grey.shade100,
                                    ),
                                    Expanded(
                                      child: Column(
                                        children: [
                                          Text(
                                            '반대',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color:
                                                  isDark
                                                      ? Colors
                                                          .redAccent
                                                          .shade100
                                                      : Colors.redAccent,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '$noVotes 명',
                                            style: TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w900,
                                              color:
                                                  isDark
                                                      ? Colors
                                                          .redAccent
                                                          .shade100
                                                      : Colors.redAccent,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                Divider(
                                  height: 28,
                                  thickness: 1,
                                  color:
                                      isDark ? const Color(0xFF2E2E38) : null,
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              isDark
                                                  ? const Color(0xFF1A2D22)
                                                  : Colors.green.shade50,
                                          foregroundColor:
                                              isDark
                                                  ? Colors.green.shade300
                                                  : Colors.green.shade800,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.thumb_up_alt_rounded,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          '찬성',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        onPressed:
                                            () => _voteOnWishlist(
                                              schedule.id,
                                              true,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              isDark
                                                  ? const Color(0xFF2D1A1A)
                                                  : Colors.red.shade50,
                                          foregroundColor:
                                              isDark
                                                  ? Colors.redAccent.shade100
                                                  : Colors.redAccent.shade700,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.thumb_down_alt_rounded,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          '반대',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        onPressed:
                                            () => _voteOnWishlist(
                                              schedule.id,
                                              false,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (votes.isNotEmpty) ...[
                                  Divider(
                                    height: 20,
                                    thickness: 1,
                                    color:
                                        isDark ? const Color(0xFF2E2E38) : null,
                                  ),
                                  Text(
                                    '참여 현황',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  ListView.builder(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    itemCount: votes.length,
                                    itemBuilder: (context, idx) {
                                      final voteItem = votes[idx];
                                      final member = workspace.members
                                          .firstWhere(
                                            (m) => m.id == voteItem.userId,
                                            orElse:
                                                () => TripMember(
                                                  id: voteItem.userId,
                                                  name: '동행자',
                                                  role: 'viewer',
                                                  status: 'accepted',
                                                ),
                                          );
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4.0,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              member.name,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: colors.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              voteItem.vote ? '가고싶음' : '보류',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color:
                                                    voteItem.vote
                                                        ? colors.primary
                                                        : colors.danger,
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // 3. Associated Place Card & Interactive Star Rating
                        if (associatedPlace != null) ...[
                          Container(
                            padding: const EdgeInsets.all(20.0),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color:
                                    isDark
                                        ? const Color(0xFF1E1E24)
                                        : Colors.grey.shade100,
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '연동된 여행 장소',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                InkWell(
                                  onTap: () async {
                                    final query = Uri.encodeComponent(
                                      '${associatedPlace.name} ${associatedPlace.address}',
                                    );
                                    final url = Uri.parse(
                                      'https://www.google.com/maps/search/?api=1&query=$query',
                                    );
                                    if (await canLaunchUrl(url)) {
                                      await launchUrl(
                                        url,
                                        mode: LaunchMode.externalApplication,
                                      );
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(14),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4.0,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 46,
                                          height: 46,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color:
                                                isDark
                                                    ? const Color(0xFF1E2D3D)
                                                    : Colors.blue.shade50,
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                          child: Text(
                                            _getCategoryIcon(
                                              associatedPlace.category,
                                            ),
                                            style: const TextStyle(
                                              fontSize: 22,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                associatedPlace.name,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.bold,
                                                  color: colors.textPrimary,
                                                  decoration:
                                                      TextDecoration.underline,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                associatedPlace.address,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: colors.textSecondary,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          Icons.open_in_new_rounded,
                                          size: 16,
                                          color: colors.textSecondary,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                // Interactive Rating Area (Only if confirmed schedule)
                                if (!_isWishlist) ...[
                                  Divider(
                                    height: 28,
                                    thickness: 1,
                                    color:
                                        isDark ? const Color(0xFF2C2C35) : null,
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '장소 평점 매기기',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: colors.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _ratingsCount > 0
                                                ? '평균 ${_averageRating.toStringAsFixed(1)} ($_ratingsCount명 참여)'
                                                : '아직 평가가 없습니다.',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: colors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                      _isLoadingRatings
                                          ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                          : Row(
                                            children: List.generate(5, (index) {
                                              final starIndex = index + 1;
                                              final isFilled =
                                                  starIndex <= _myRating;
                                              return GestureDetector(
                                                onTap:
                                                    () => _saveRating(
                                                      associatedPlace.id,
                                                      starIndex,
                                                    ),
                                                child: Icon(
                                                  isFilled
                                                      ? Icons.star_rounded
                                                      : Icons
                                                          .star_border_rounded,
                                                  color:
                                                      isFilled
                                                          ? Colors.amber
                                                          : (isDark
                                                              ? Colors
                                                                  .grey
                                                                  .shade700
                                                              : Colors
                                                                  .grey
                                                                  .shade300),
                                                  size: 24,
                                                ),
                                              );
                                            }),
                                          ),
                                    ],
                                  ),
                                  if (_detailedRatings.isNotEmpty) ...[
                                    Divider(
                                      height: 20,
                                      thickness: 1,
                                      color:
                                          isDark
                                              ? const Color(0xFF2C2C35)
                                              : null,
                                    ),
                                    Text(
                                      '동행자 평가 피드백',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    ListView.builder(
                                      shrinkWrap: true,
                                      physics:
                                          const NeverScrollableScrollPhysics(),
                                      itemCount: _detailedRatings.length,
                                      itemBuilder: (context, idx) {
                                        final rating = _detailedRatings[idx];
                                        final name = rating['name'] as String;
                                        final stars = rating['rating'] as int;
                                        final avatarUrl =
                                            rating['avatarUrl'] as String;

                                        // Find member avatar URL as fallback
                                        final member = workspace.members
                                            .firstWhere(
                                              (m) => m.id == rating['userId'],
                                              orElse:
                                                  () => TripMember(
                                                    id:
                                                        rating['userId']
                                                            as String,
                                                    name: name,
                                                    role: 'viewer',
                                                    status: 'accepted',
                                                  ),
                                            );
                                        final finalAvatar =
                                            avatarUrl.isNotEmpty
                                                ? avatarUrl
                                                : (member.avatarUrl ??
                                                    'https://images.unsplash.com/photo-1534528741775-53994a69daeb?q=80&w=200');

                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6.0,
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Row(
                                                children: [
                                                  CircleAvatar(
                                                    radius: 12,
                                                    backgroundColor: AppColors
                                                        .primary
                                                        .withAlpha(20),
                                                    backgroundImage:
                                                        CachedNetworkImageProvider(
                                                          finalAvatar,
                                                        ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    name,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: colors.textPrimary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              Row(
                                                children: List.generate(5, (
                                                  starIdx,
                                                ) {
                                                  final isFilled =
                                                      starIdx < stars;
                                                  return Icon(
                                                    isFilled
                                                        ? Icons.star_rounded
                                                        : Icons
                                                            .star_border_rounded,
                                                    color:
                                                        isFilled
                                                            ? Colors.amber
                                                            : (isDark
                                                                ? Colors
                                                                    .grey
                                                                    .shade800
                                                                : Colors
                                                                    .grey
                                                                    .shade200),
                                                    size: 14,
                                                  );
                                                }),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // 4. Share Links Card
                        Container(
                          padding: const EdgeInsets.all(20.0),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color:
                                  isDark
                                      ? const Color(0xFF1E1E24)
                                      : Colors.grey.shade100,
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '🔗 관련 공유 링크',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  if (!isViewer)
                                    InkWell(
                                      onTap: () => _showAddLinkSheet(schedule),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        child: Text(
                                          '+ 추가',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: colors.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (meta.links.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12.0,
                                  ),
                                  child: Center(
                                    child: Text(
                                      '등록된 유튜브 또는 블로그 링크가 없습니다.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                ListView.separated(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: meta.links.length,
                                  separatorBuilder:
                                      (context, idx) => Divider(
                                        color:
                                            isDark
                                                ? const Color(0xFF2E2E38)
                                                : Colors.grey.shade100,
                                        height: 16,
                                      ),
                                  itemBuilder: (context, idx) {
                                    final link = meta.links[idx];
                                    final type =
                                        link['type'] as String? ?? 'youtube';
                                    final isYoutube = type == 'youtube';
                                    final url = link['url'] as String? ?? '';
                                    final comment =
                                        link['comment'] as String? ?? '';

                                    return Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color:
                                                isYoutube
                                                    ? (isDark
                                                        ? const Color(
                                                          0xFF2D1A1A,
                                                        )
                                                        : Colors.red.shade50)
                                                    : (isDark
                                                        ? const Color(
                                                          0xFF1A2D22,
                                                        )
                                                        : Colors.green.shade50),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Icon(
                                            isYoutube
                                                ? Icons.play_circle_fill_rounded
                                                : Icons.article_rounded,
                                            size: 14,
                                            color:
                                                isYoutube
                                                    ? (isDark
                                                        ? Colors
                                                            .redAccent
                                                            .shade100
                                                        : Colors.red.shade700)
                                                    : (isDark
                                                        ? Colors.green.shade300
                                                        : Colors
                                                            .green
                                                            .shade700),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: GestureDetector(
                                            onTap: () async {
                                              final uri = Uri.parse(url);
                                              if (await canLaunchUrl(uri)) {
                                                await launchUrl(
                                                  uri,
                                                  mode:
                                                      LaunchMode
                                                          .externalApplication,
                                                );
                                              }
                                            },
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  comment.isNotEmpty
                                                      ? comment
                                                      : (isYoutube
                                                          ? '유튜브 비디오 보기'
                                                          : '블로그 리뷰 보기'),
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.bold,
                                                    color: colors.textPrimary,
                                                    decoration:
                                                        TextDecoration
                                                            .underline,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  url,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    color: colors.textLight,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (!isViewer)
                                          IconButton(
                                            icon: Icon(
                                              Icons.delete_outline_rounded,
                                              color: colors.textLight,
                                              size: 18,
                                            ),
                                            onPressed:
                                                () =>
                                                    _removeLink(schedule, idx),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        if (!_isWishlist) ...[
                          // 5. Associated Expenses Card
                          Container(
                            padding: const EdgeInsets.all(20.0),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color:
                                    isDark
                                        ? const Color(0xFF1E1E24)
                                        : Colors.grey.shade100,
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '연동 경비 지출',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    if (!isViewer)
                                      InkWell(
                                        onTap:
                                            () => context.push(
                                              '/trips/${widget.tripId}/expense/add?scheduleId=${schedule.id}',
                                            ),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          child: Text(
                                            '+ 추가',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: colors.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                if (associatedExpenses.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12.0,
                                    ),
                                    child: Center(
                                      child: Text(
                                        '이 일정과 관련된 경비 지출이 없습니다.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  )
                                else ...[
                                  ListView.builder(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    itemCount: associatedExpenses.length,
                                    itemBuilder: (context, idx) {
                                      final exp = associatedExpenses[idx];
                                      final payer = workspace.members
                                          .firstWhere(
                                            (m) => m.id == exp.paidBy,
                                            orElse:
                                                () => TripMember(
                                                  id: exp.paidBy,
                                                  name: '동행자',
                                                  role: 'viewer',
                                                  status: 'accepted',
                                                  avatarUrl: null,
                                                ),
                                          );
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6.0,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    exp.title,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      color: colors.textPrimary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    '결제자: ${payer.name}',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color:
                                                          colors.textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Text(
                                              '${_currencySymbol(exp.currency)} ${exp.totalAmount.toStringAsFixed(0)}',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: colors.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                  Divider(
                                    height: 20,
                                    thickness: 1,
                                    color:
                                        isDark ? const Color(0xFF2E2E38) : null,
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '원화 정산 기준 총합',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                      Text(
                                        '총 ${totalExpenseAmount.toStringAsFixed(0)} ${workspace.trip.baseCurrency}',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                          color:
                                              isDark
                                                  ? Colors.redAccent.shade100
                                                  : Colors.redAccent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // 6. Travel Photos Card (Grid & Viewer)
                        Container(
                          padding: const EdgeInsets.all(20.0),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color:
                                  isDark
                                      ? const Color(0xFF1E1E24)
                                      : Colors.grey.shade100,
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '관련 추억 사진',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  if (!isViewer)
                                    InkWell(
                                      onTap: () => _uploadPhotos(schedule),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        child: Text(
                                          '+ 추가',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: colors.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (_uploadingPhoto &&
                                  _photoUploadProgress.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12.0),
                                  child: Row(
                                    children: [
                                      const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        _photoUploadProgress,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (associatedPhotos.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12.0,
                                  ),
                                  child: Center(
                                    child: Text(
                                      '이 일정과 연동된 사진이 아직 없습니다.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: associatedPhotos.length,
                                  gridDelegate:
                                      const SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: 3,
                                        crossAxisSpacing: 8,
                                        mainAxisSpacing: 8,
                                      ),
                                  itemBuilder: (context, idx) {
                                    final photo = associatedPhotos[idx];
                                    final imageUrl =
                                        photo.thumbnailUrl.isNotEmpty
                                            ? photo.thumbnailUrl
                                            : photo.displayUrl;
                                    final fullImageUrl =
                                        photo.displayUrl.isNotEmpty
                                            ? photo.displayUrl
                                            : photo.thumbnailUrl;

                                    return GestureDetector(
                                      onTap: () {
                                        showDialog(
                                          context: context,
                                          builder:
                                              (context) => Dialog(
                                                backgroundColor:
                                                    Colors.transparent,
                                                child: InteractiveViewer(
                                                  child: CachedNetworkImage(
                                                    imageUrl: fullImageUrl,
                                                    fit: BoxFit.contain,
                                                  ),
                                                ),
                                              ),
                                        );
                                      },
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: CachedNetworkImage(
                                          imageUrl: imageUrl,
                                          fit: BoxFit.cover,
                                          placeholder:
                                              (context, url) => Container(
                                                color:
                                                    isDark
                                                        ? const Color(
                                                          0xFF2C2C35,
                                                        )
                                                        : Colors.grey.shade100,
                                              ),
                                          errorWidget:
                                              (context, url, err) => const Icon(
                                                Icons.broken_image,
                                              ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
            ],
          ),
        );
      },
    );
  }
}

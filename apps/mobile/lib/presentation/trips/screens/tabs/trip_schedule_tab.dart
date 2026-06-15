import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/trip_models.dart';
import '../../viewmodels/trip_schedule_viewmodel.dart';
import '../../viewmodels/trip_workspace_viewmodel.dart';
import '../../widgets/schedule_ui_helpers.dart';
import '../add_schedule_screen.dart';
import '../../../common_widgets/custom_dropdown.dart';

class TripScheduleTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripScheduleTab({super.key, required this.workspace});

  @override
  ConsumerState<TripScheduleTab> createState() => _TripScheduleTabState();
}

class _TripScheduleTabState extends ConsumerState<TripScheduleTab> {
  String? _currentUserId;
  late String _selectedDate;
  bool _isEditMode = false;
  bool _requestedPhotoRefresh = false;

  @override
  void initState() {
    super.initState();
    final days = getTripDays(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
    _selectedDate = dateKey(days.first);
    _currentUserId = Supabase.instance.client.auth.currentUser?.id;
    _initSchedules();
    _ensurePhotosLoaded();
  }

  @override
  void didUpdateWidget(covariant TripScheduleTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace != widget.workspace) {
      final days = getTripDays(
        widget.workspace.trip.startDate,
        widget.workspace.trip.endDate,
      );
      final validDates = days.map(dateKey).toSet();
      if (!validDates.contains(_selectedDate)) {
        _selectedDate = dateKey(days.first);
      }
      _currentUserId = Supabase.instance.client.auth.currentUser?.id;
      _initSchedules();
      _ensurePhotosLoaded();
    }
  }

  void _initSchedules() {
    Future.microtask(() {
      ref
          .read(
            tripScheduleViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(
            widget.workspace.schedules
                .where(
                  (item) =>
                      item.status == 'confirmed' || item.status == 'wishlist',
                )
                .toList(),
          );
    });
  }

  void _showAddScheduleDialog() {
    showDialog(
      context: context,
      useRootNavigator: true,
      builder:
          (context) => AddScheduleDialog(
            tripId: widget.workspace.trip.id,
            initialDay:
                _selectedDate == 'wishlist' ? 'wishlist' : _selectedDate,
          ),
    );
  }

  void _ensurePhotosLoaded() {
    if (_requestedPhotoRefresh || widget.workspace.photos.isNotEmpty) return;
    _requestedPhotoRefresh = true;
    Future.microtask(() {
      ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id, includePhotos: true);
    });
  }

  bool get _isViewer {
    final member = widget.workspace.members.firstWhere(
      (item) => item.id == _currentUserId,
      orElse:
          () => TripMember(
            id: _currentUserId ?? '',
            name: '사용자',
            role: 'viewer',
            status: 'accepted',
          ),
    );
    return member.role == 'viewer';
  }

  List<ScheduleItem> _daySchedules(List<ScheduleItem> schedules, String day) {
    return schedules
        .where((item) => item.status == 'confirmed')
        .where(
          (item) =>
              scheduleDateKey(item, widget.workspace.trip.startDate) == day,
        )
        .toList()
      ..sort((left, right) => left.sortOrder.compareTo(right.sortOrder));
  }

  List<ScheduleItem> _wishlistSchedules(List<ScheduleItem> schedules) {
    final candidates = schedules.where((s) => s.status == 'wishlist').toList();
    candidates.sort((l, r) {
      final lVotes =
          widget.workspace.scheduleVotes
              .where((v) => v.scheduleId == l.id && v.vote)
              .length;
      final rVotes =
          widget.workspace.scheduleVotes
              .where((v) => v.scheduleId == r.id && v.vote)
              .length;
      return rVotes.compareTo(lVotes);
    });
    return candidates;
  }

  Future<void> _voteOnWishlistPlace(String scheduleId, bool vote) async {
    final client = Supabase.instance.client;
    if (_currentUserId == null) return;

    try {
      final existingVotes =
          await client
              .from('schedule_votes')
              .select('id, vote')
              .eq('schedule_id', scheduleId)
              .eq('user_id', _currentUserId!)
              .maybeSingle();

      if (existingVotes != null) {
        if (existingVotes['vote'] == vote) {
          await client
              .from('schedule_votes')
              .delete()
              .eq('id', existingVotes['id']);
        } else {
          await client
              .from('schedule_votes')
              .update({'vote': vote})
              .eq('id', existingVotes['id']);
        }
      } else {
        await client.from('schedule_votes').insert({
          'trip_id': widget.workspace.trip.id,
          'schedule_id': scheduleId,
          'user_id': _currentUserId!,
          'vote': vote,
        });
      }

      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('투표 처리 실패: $e')));
      }
    }
  }

  Place? _placeFor(ScheduleItem item) {
    if (item.placeId == null) return null;
    for (final place in widget.workspace.places) {
      if (place.id == item.placeId) return place;
    }
    return null;
  }

  String _expenseSummary(ScheduleItem item) {
    final expenses =
        widget.workspace.expenses
            .where(
              (expense) => expense.scheduleId == item.id && !expense.isDeposit,
            )
            .toList();
    if (expenses.isEmpty) {
      return widget.workspace.trip.baseCurrency == 'JPY'
          ? '0엔'
          : widget.workspace.trip.baseCurrency == 'USD'
          ? r'$0'
          : '0원';
    }

    final totals = <String, double>{};
    for (final expense in expenses) {
      totals[expense.currency] =
          (totals[expense.currency] ?? 0) + expense.totalAmount;
    }

    return totals.entries
        .map(
          (entry) =>
              '${currencySymbol(entry.key)} ${entry.value.toStringAsFixed(0)}',
        )
        .join(' + ');
  }

  // ignore: unused_element
  InputDecoration _fieldDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      filled: true,
      fillColor: AppColors.background,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  Future<bool> _confirmDelete(String title) async {
    final result = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 28),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '일정 삭제',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '"$title" 일정을 삭제하시겠습니까?',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            foregroundColor: AppColors.textPrimary,
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('취소'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            backgroundColor: const Color(0xFFEF4444),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('삭제'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
    );

    return result == true;
  }

  Future<void> _deleteSchedule(ScheduleItem item) async {
    final confirmed = await _confirmDelete(item.title);
    if (!confirmed) return;

    try {
      await Supabase.instance.client
          .from('schedules')
          .delete()
          .eq('id', item.id);
      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id, includePhotos: true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('일정 삭제 실패: $error')));
    }
  }

  Future<void> _addSchedule({
    required String day,
    required String title,
    required String? time,
    required String description,
    required String? placeId,
    GooglePlaceInfo? googlePlace,
  }) async {
    if (_currentUserId == null) return;

    final schedules = ref.read(
      tripScheduleViewModelProvider(widget.workspace.trip.id),
    );
    final daySchedules = _daySchedules(schedules, day);
    final startAt = buildScheduleDateTime(day, time);

    try {
      String? finalPlaceId = placeId;

      // 만약 검색한 구글 장소가 연동된다면 places 테이블에 선 저장
      if (googlePlace != null) {
        String coverUrl = '';
        if (googlePlace.photoName != null) {
          coverUrl =
              '/api/places/photo?name=${Uri.encodeComponent(googlePlace.photoName!)}&maxWidthPx=800';
        } else if (googlePlace.coverImage != null) {
          coverUrl = googlePlace.coverImage!;
        }
        final memo = coverUrl.isNotEmpty ? '[coverImage: $coverUrl]' : '';

        final newPlaceResponse =
            await Supabase.instance.client
                .from('places')
                .insert({
                  'trip_id': widget.workspace.trip.id,
                  'name': googlePlace.name,
                  'address': googlePlace.address,
                  'lat': googlePlace.lat,
                  'lng': googlePlace.lng,
                  'category': googlePlace.category,
                  'memo': memo,
                  'created_by': _currentUserId,
                })
                .select('id')
                .single();
        finalPlaceId = newPlaceResponse['id'] as String;
      }

      await Supabase.instance.client.from('schedules').insert({
        'trip_id': widget.workspace.trip.id,
        'title': title,
        'description': description,
        'start_at': startAt,
        'end_at': startAt,
        'sort_order': daySchedules.length + 1,
        'created_by': _currentUserId,
        'status': 'confirmed',
        'place_id': finalPlaceId,
      });

      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id, includePhotos: true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('일정 추가 실패: $error')));
    }
  }

  // ignore: unused_element
  void _showAddScheduleSheet(String day) {
    final titleController = TextEditingController();
    final googleSearchController = TextEditingController();
    final memoController = TextEditingController();

    String selectedCategory = 'etc';
    String? pickedAmpm;
    String? pickedHour;
    String? pickedMinute;

    List<dynamic> searchResults = [];
    bool isSearching = false;
    GooglePlaceInfo? linkedGooglePlace;

    final List<String> ampmList = ['오전', '오후'];
    final List<String> hourList = List.generate(
      12,
      (i) => (i + 1).toString().padLeft(2, '0'),
    );
    final List<String> minuteList = List.generate(
      12,
      (i) => (i * 5).toString().padLeft(2, '0'),
    );

    final Map<String, String> categoryLabels = {
      'restaurant': '식당',
      'cafe': '카페',
      'accommodation': '숙소',
      'landmark': '관광지',
      'shopping': '쇼핑',
      'airport': '공항',
      'transport': '교통',
      'etc': '기타 (자유 일정)',
    };

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(90),
      builder:
          (sheetContext) => StatefulBuilder(
            builder: (modalContext, setModalState) {
              final keyboardBottom =
                  MediaQuery.of(modalContext).viewInsets.bottom;

              InputDecoration inputDeco(String hintText) {
                return InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFFF9FAFB),
                  hintText: hintText,
                  hintStyle: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 1.5,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                );
              }

              return Container(
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                padding: EdgeInsets.fromLTRB(20, 12, 20, keyboardBottom + 20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFD1D5DB),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          const Icon(
                            Icons.calendar_month,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '일정 등록 ($day)',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '장소 이름 (필수)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: titleController,
                        decoration: inputDeco(
                          '장소를 직접 입력하거나 아래 구글맵으로 검색하여 선택하세요.',
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '구글맵 장소 연동 (선택사항)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: googleSearchController,
                              decoration: inputDeco('예: 야끼니꾸, 신사, 온천 등 검색...'),
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton(
                            onPressed:
                                isSearching
                                    ? null
                                    : () async {
                                      final query =
                                          googleSearchController.text.trim();
                                      if (query.isEmpty) return;

                                      final prefix =
                                          widget.workspace.trip.title
                                              .replaceAll(
                                                RegExp(r'\s*여행\s*$'),
                                                '',
                                              )
                                              .trim();

                                      setModalState(() {
                                        isSearching = true;
                                        searchResults = [];
                                      });

                                      final searchQuery =
                                          prefix.isNotEmpty &&
                                                  !query.startsWith(prefix)
                                              ? '$prefix $query'
                                              : query;

                                      try {
                                        final response = await Supabase
                                            .instance
                                            .client
                                            .functions
                                            .invoke(
                                              'google-places',
                                              queryParameters: {
                                                'action': 'search',
                                              },
                                              body: {'query': searchQuery},
                                              headers: {
                                                'Content-Type':
                                                    'application/json',
                                              },
                                            );

                                        if (response.data != null &&
                                            response.data['results'] != null) {
                                          setModalState(() {
                                            searchResults =
                                                response.data['results']
                                                    as List<dynamic>;
                                          });
                                        }
                                      } catch (e) {
                                        if (modalContext.mounted) {
                                          ScaffoldMessenger.of(
                                            modalContext,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text('장소 검색 실패: $e'),
                                            ),
                                          );
                                        }
                                      } finally {
                                        setModalState(() {
                                          isSearching = false;
                                        });
                                      }
                                    },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              elevation: 0,
                            ),
                            child:
                                isSearching
                                    ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                    : const Text(
                                      '검색',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                          ),
                        ],
                      ),
                      if (searchResults.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 180),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9FAFB),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: searchResults.length,
                            separatorBuilder:
                                (context, index) => const Divider(
                                  height: 1,
                                  color: Color(0xFFE2E8F0),
                                ),
                            itemBuilder: (context, index) {
                              final item = searchResults[index];
                              final photoName = item['photoName'] as String?;
                              final coverImage = item['coverImage'] ?? '';
                              final finalPhoto =
                                  photoName != null
                                      ? 'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=${Uri.encodeComponent(photoName)}'
                                      : coverImage;

                              return ListTile(
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: CachedNetworkImage(
                                    imageUrl: finalPhoto,
                                    width: 40,
                                    height: 40,
                                    fit: BoxFit.cover,
                                    errorWidget:
                                        (context, url, err) => Container(
                                          width: 40,
                                          height: 40,
                                          color: Colors.grey.shade200,
                                          child: const Icon(
                                            Icons.place_outlined,
                                            size: 18,
                                            color: Colors.grey,
                                          ),
                                        ),
                                  ),
                                ),
                                title: Text(
                                  item['name'] ?? '',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  item['address'] ?? '',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                onTap: () {
                                  setModalState(() {
                                    titleController.text = item['name'] ?? '';
                                    if (categoryLabels.containsKey(
                                      item['category'],
                                    )) {
                                      selectedCategory = item['category'];
                                    }
                                    linkedGooglePlace = GooglePlaceInfo(
                                      name: item['name'] ?? '',
                                      address: item['address'] ?? '',
                                      lat: (item['lat'] as num).toDouble(),
                                      lng: (item['lng'] as num).toDouble(),
                                      category: item['category'] ?? 'etc',
                                      photoName: item['photoName'] as String?,
                                      coverImage: item['coverImage'] as String?,
                                    );
                                    searchResults = [];
                                  });
                                },
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      const Text(
                        '분류 카테고리',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      CustomDropdownFormField<String>(
                        value: selectedCategory,
                        decoration: inputDeco(''),
                        items:
                            categoryLabels.entries.map((e) {
                              return DropdownMenuItem<String>(
                                value: e.key,
                                child: Text(e.value),
                              );
                            }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() {
                              selectedCategory = val;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(16.0),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '시간 설정 (선택사항)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: CustomDropdownFormField<String?>(
                                    value: pickedAmpm,
                                    decoration: inputDeco(''),
                                    hint: const Text(
                                      '오전/오후',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                    items: [
                                      const DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text(
                                          '오전/오후',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      ...ampmList.map(
                                        (e) => DropdownMenuItem<String?>(
                                          value: e,
                                          child: Text(
                                            e,
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    onChanged:
                                        (val) => setModalState(
                                          () => pickedAmpm = val,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: CustomDropdownFormField<String?>(
                                    value: pickedHour,
                                    decoration: inputDeco(''),
                                    hint: const Text(
                                      '시',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                    items: [
                                      const DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text(
                                          '시',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      ...hourList.map(
                                        (e) => DropdownMenuItem<String?>(
                                          value: e,
                                          child: Text(
                                            e,
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    onChanged:
                                        (val) => setModalState(
                                          () => pickedHour = val,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: CustomDropdownFormField<String?>(
                                    value: pickedMinute,
                                    decoration: inputDeco(''),
                                    hint: const Text(
                                      '분',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                    items: [
                                      const DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text(
                                          '분',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      ...minuteList.map(
                                        (e) => DropdownMenuItem<String?>(
                                          value: e,
                                          child: Text(
                                            e,
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    onChanged:
                                        (val) => setModalState(
                                          () => pickedMinute = val,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              '* 세 개의 항목을 모두 선택하면 시간이 설정됩니다. 비워두시면 시간 미지정으로 저장됩니다.',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '상세 메모',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: memoController,
                        minLines: 3,
                        maxLines: 4,
                        decoration: inputDeco('일정에 대한 추가 메모나 정보를 적어보세요...'),
                        style: const TextStyle(fontSize: 13, height: 1.4),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: () async {
                          final title = titleController.text.trim();
                          if (title.isEmpty) return;

                          String? finalTime;
                          if (pickedAmpm != null &&
                              pickedHour != null &&
                              pickedMinute != null) {
                            int h = int.parse(pickedHour!);
                            if (pickedAmpm == '오후' && h != 12) {
                              h += 12;
                            } else if (pickedAmpm == '오전' && h == 12) {
                              h = 0;
                            }
                            finalTime =
                                '${h.toString().padLeft(2, '0')}:${pickedMinute!.padLeft(2, '0')}';
                          }

                          Navigator.pop(sheetContext);

                          // 만약 구글 장소가 연동되지 않았고, 카테고리가 etc가 아닐 때 title에 기반한 category 정보가 필요하다면
                          // linkedGooglePlace를 갱신
                          if (linkedGooglePlace == null &&
                              selectedCategory != 'etc') {
                            // 기본 lat/lng 0으로 처리하거나 연동없이 일정만 추가
                          }

                          await _addSchedule(
                            day: day,
                            title: title,
                            time: finalTime,
                            description: memoController.text.trim(),
                            placeId: null,
                            googlePlace: linkedGooglePlace,
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          elevation: 0,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Icon(Icons.check, size: 18),
                            SizedBox(width: 6),
                            Text(
                              '등록 완료',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ],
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

  double _calculateDistance(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const p = 0.017453292519943295; // math.PI / 180
    final a =
        0.5 -
        math.cos((lat2 - lat1) * p) / 2 +
        math.cos(lat1 * p) *
            math.cos(lat2 * p) *
            (1 - math.cos((lng2 - lng1) * p)) /
            2;
    return 12742 * math.asin(math.sqrt(a)); // km 반환
  }

  String? _getTravelText(Place? p1, Place? p2) {
    if (p1 == null || p2 == null) return null;
    if (p1.lat == 0 && p1.lng == 0) return null;
    if (p2.lat == 0 && p2.lng == 0) return null;

    final dist = _calculateDistance(p1.lat, p1.lng, p2.lat, p2.lng);
    if (dist < 0.05) return null; // 50m 미만은 표시하지 않음

    // 평균 시속 45km/h 가정: 분 = 거리 * 1.33
    int minutes = (dist * 1.33).round();
    if (minutes < 1) minutes = 1;

    return '차로 $minutes분 이동 (${dist.toStringAsFixed(1)}km)';
  }

  Widget _buildTravelTimeRow(String travelText) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(
          width: 36,
          child: Center(
            child: SizedBox(
              width: 2,
              height: 40,
              child: DecoratedBox(
                decoration: BoxDecoration(color: AppColors.border),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Row(
          children: [
            const Icon(
              Icons.directions_car_outlined,
              size: 14,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              travelText,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final days = getTripDays(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
    final schedules = ref.watch(
      tripScheduleViewModelProvider(widget.workspace.trip.id),
    );
    final isWishlistSelected = _selectedDate == 'wishlist';
    final selectedSchedules =
        isWishlistSelected
            ? _wishlistSchedules(schedules)
            : _daySchedules(schedules, _selectedDate);

    return Scaffold(
      backgroundColor: colors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ScheduleHeader(
            isEditMode: _isEditMode,
            isViewer: _isViewer,
            onToggleEdit: () => setState(() => _isEditMode = !_isEditMode),
            onAddSchedule: _showAddScheduleDialog,
          ),
          if (!_isEditMode)
            _DateSelector(
              days: days,
              selectedDate: _selectedDate,
              onSelect: (day) => setState(() => _selectedDate = day),
            ),
          Expanded(
            child:
                _isEditMode
                    ? _EditScheduleList(
                      days: days,
                      schedules: schedules,
                      tripStartDate: widget.workspace.trip.startDate,
                      onReorder: (day, oldIndex, newIndex) {
                        ref
                            .read(
                              tripScheduleViewModelProvider(
                                widget.workspace.trip.id,
                              ).notifier,
                            )
                            .reorderSchedulesInDay(day, oldIndex, newIndex);
                      },
                      itemBuilder: (item, index, total, day) {
                        final dayItems =
                            schedules
                                .where((s) => s.status == 'confirmed')
                                .where(
                                  (s) =>
                                      scheduleDateKey(
                                        s,
                                        widget.workspace.trip.startDate,
                                      ) ==
                                      day,
                                )
                                .toList()
                              ..sort(
                                (l, r) => l.sortOrder.compareTo(r.sortOrder),
                              );
                        return _buildTimelineItem(
                          item: item,
                          index: index,
                          total: total,
                          day: day,
                          compact: true,
                          allDaySchedules: dayItems,
                        );
                      },
                    )
                    : selectedSchedules.isEmpty
                    ? _EmptyScheduleState(
                      canAdd: false, // 모든 추가는 FAB로 처리하므로 인라인 버튼 제거
                      onAdd: _showAddScheduleDialog,
                      isWishlist: isWishlistSelected,
                    )
                    : isWishlistSelected
                    ? ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      itemCount: selectedSchedules.length,
                      itemBuilder:
                          (context, index) => _buildWishlistItem(
                            item: selectedSchedules[index],
                            index: index,
                          ),
                    )
                    : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      itemCount: selectedSchedules.length,
                      itemBuilder:
                          (context, index) => _buildTimelineItem(
                            item: selectedSchedules[index],
                            index: index,
                            total: selectedSchedules.length,
                            day: _selectedDate,
                            compact: false,
                            allDaySchedules: selectedSchedules,
                          ),
                    ),
          ),
        ],
      ),
      floatingActionButton:
          (!_isViewer && !_isEditMode)
              ? FloatingActionButton(
                onPressed: _showAddScheduleDialog,
                backgroundColor: colors.primary,
                child: const Icon(Icons.add, color: Colors.white),
              )
              : null,
    );
  }

  Widget _buildTimelineItem({
    required ScheduleItem item,
    required int index,
    required int total,
    required String day,
    required bool compact,
    required List<ScheduleItem> allDaySchedules,
  }) {
    final time = scheduleTimeLabel(item);
    final meta = parseScheduleMeta(item.description);
    final place = _placeFor(item);
    final category = place == null ? '' : placeCategoryLabel(place.category);
    final expense = _expenseSummary(item);

    // 업로드된 사진 중 이 일정에 연결된 첫 번째 사진 사용
    final schedulePhotos =
        widget.workspace.photos.where((p) => p.scheduleId == item.id).toList();
    final firstPhoto = schedulePhotos.isNotEmpty ? schedulePhotos.first : null;

    // 커버 이미지 파싱 및 구글 플레이스 사진 프록시 URL fallback 적용
    String? placeImageUrl;
    if (firstPhoto != null) {
      // 업로드된 사진이 있으면 우선 사용
      placeImageUrl =
          firstPhoto.thumbnailUrl.isNotEmpty
              ? firstPhoto.thumbnailUrl
              : firstPhoto.displayUrl;
    } else {
      String rawCover = '';

      // 1. 일정 설명(item.description)에서 [coverImage: ...] 파싱 시도
      final scheduleDesc = item.description;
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

      // 2. 일정에 coverImage가 없다면 place.memo에서 파싱 시도
      if (rawCover.isEmpty && place != null) {
        final memo = place.memo;
        if (memo.startsWith('[coverImage:')) {
          final match = RegExp(r'^\[coverImage:\s*([^\]]+)\]').firstMatch(memo);
          if (match != null) {
            rawCover = match.group(1) ?? '';
          }
        }
      }

      if (rawCover.isNotEmpty) {
        if (rawCover.startsWith('http') || rawCover.startsWith('file://')) {
          placeImageUrl = rawCover;
        } else if (rawCover.startsWith('/')) {
          final pathOnly = rawCover.replaceFirst('/api/places/photo?name=', '');
          placeImageUrl =
              'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=$pathOnly';
        } else {
          placeImageUrl = Supabase.instance.client.storage
              .from('trip-assets')
              .getPublicUrl(rawCover);
        }
      } else if (place != null) {
        // 3. 구글 플레이스 사진 fallback
        placeImageUrl =
            'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=${Uri.encodeComponent(place.name)}';
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final nextItem = (index < total - 1) ? allDaySchedules[index + 1] : null;
    final place1 = place;
    final place2 = nextItem != null ? _placeFor(nextItem) : null;
    final travelText = _getTravelText(place1, place2);

    return Column(
      key: ValueKey(item.id),
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 36,
                child: Column(
                  children: [
                    Container(
                      width: 2,
                      height: 16,
                      color:
                          index == 0
                              ? Colors.transparent
                              : (isDark
                                  ? const Color(0xFF1E1E24)
                                  : colors.border),
                    ),
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.primary, width: 2),
                        color: isDark ? const Color(0xFF161619) : Colors.white,
                      ),
                    ),
                    Expanded(
                      child: Container(
                        width: 2,
                        color:
                            index == total - 1 && travelText == null
                                ? Colors.transparent
                                : (isDark
                                    ? const Color(0xFF1E1E24)
                                    : colors.border),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap:
                      compact
                          ? null
                          : () => context.push(
                            '/trips/${widget.workspace.trip.id}/schedule/${item.id}',
                          ),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color:
                            isDark
                                ? const Color(0xFF1E1E24)
                                : const Color(0xFFE5E7EB),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 좌측 장소 사진
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 80,
                            height: 80,
                            color: colors.background,
                            child:
                                placeImageUrl != null
                                    ? CachedNetworkImage(
                                      imageUrl: placeImageUrl,
                                      fit: BoxFit.cover,
                                      placeholder:
                                          (context, url) => Container(
                                            color: colors.background,
                                          ),
                                      errorWidget:
                                          (context, url, error) =>
                                              _buildPlaceIconPlaceholder(
                                                place?.category,
                                              ),
                                    )
                                    : _buildPlaceIconPlaceholder(
                                      place?.category,
                                    ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        // 우측 상세 정보
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      time,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color:
                                            time == '시간 미정'
                                                ? const Color(0xFF9CA3AF)
                                                : AppColors.primary,
                                      ),
                                    ),
                                  ),
                                  if (category.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            isDark
                                                ? const Color(0xFF1E1E24)
                                                : const Color(0xFFF3F4F6),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        category,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color:
                                              isDark
                                                  ? AppColors.textSecondary
                                                  : const Color(0xFF4B5563),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        height: 1.3,
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  if (!compact && !_isViewer)
                                    IconButton(
                                      constraints: const BoxConstraints(
                                        minWidth: 36,
                                        minHeight: 36,
                                      ),
                                      padding: EdgeInsets.zero,
                                      onPressed: () => _deleteSchedule(item),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Color(0xFFEF4444),
                                        size: 18,
                                      ),
                                    ),
                                ],
                              ),
                              if (meta.memo.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  meta.memo,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                              if (!compact &&
                                  expense.isNotEmpty &&
                                  expense != '0원' &&
                                  expense != '0엔' &&
                                  expense != r'$0') ...[
                                const SizedBox(height: 6),
                                Text(
                                  expense,
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (travelText != null) ...[
          _buildTravelTimeRow(travelText),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildPlaceIconPlaceholder(String? category) {
    IconData iconData = Icons.place_outlined;
    if (category != null) {
      switch (category) {
        case 'food':
          iconData = Icons.restaurant_outlined;
          break;
        case 'cafe':
          iconData = Icons.local_cafe_outlined;
          break;
        case 'sightseeing':
          iconData = Icons.camera_alt_outlined;
          break;
        case 'hotel':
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
        color: AppColors.textSecondary.withValues(alpha: 0.5),
        size: 24,
      ),
    );
  }

  Widget _buildWishlistItem({required ScheduleItem item, required int index}) {
    final meta = parseScheduleMeta(item.description);
    final place = _placeFor(item);
    final category = place == null ? '' : placeCategoryLabel(place.category);

    final schedulePhotos =
        widget.workspace.photos.where((p) => p.scheduleId == item.id).toList();
    final firstPhoto = schedulePhotos.isNotEmpty ? schedulePhotos.first : null;

    String? placeImageUrl;
    if (firstPhoto != null) {
      placeImageUrl =
          firstPhoto.thumbnailUrl.isNotEmpty
              ? firstPhoto.thumbnailUrl
              : firstPhoto.displayUrl;
    } else {
      String rawCover = '';
      final scheduleDesc = item.description;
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

      if (rawCover.isEmpty && place != null) {
        final memo = place.memo;
        if (memo.startsWith('[coverImage:')) {
          final match = RegExp(r'^\[coverImage:\s*([^\]]+)\]').firstMatch(memo);
          if (match != null) {
            rawCover = match.group(1) ?? '';
          }
        }
      }

      if (rawCover.isNotEmpty) {
        if (rawCover.startsWith('http') || rawCover.startsWith('file://')) {
          placeImageUrl = rawCover;
        } else if (rawCover.startsWith('/')) {
          final pathOnly = rawCover.replaceFirst('/api/places/photo?name=', '');
          placeImageUrl =
              'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=$pathOnly';
        } else {
          placeImageUrl = Supabase.instance.client.storage
              .from('trip-assets')
              .getPublicUrl(rawCover);
        }
      } else if (place != null) {
        placeImageUrl =
            'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=${Uri.encodeComponent(place.name)}';
      }
    }

    final scheduleVotes =
        widget.workspace.scheduleVotes
            .where((v) => v.scheduleId == item.id)
            .toList();
    final yesVotes = scheduleVotes.where((v) => v.vote).length;
    final noVotes = scheduleVotes.where((v) => !v.vote).length;

    bool? myVote;
    for (final v in scheduleVotes) {
      if (v.userId == _currentUserId) {
        myVote = v.vote;
        break;
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap:
          () => context.push(
            '/trips/${widget.workspace.trip.id}/schedule/${item.id}',
          ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFE5E7EB),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 80,
                height: 80,
                color: AppColors.background,
                child:
                    placeImageUrl != null
                        ? CachedNetworkImage(
                          imageUrl: placeImageUrl,
                          fit: BoxFit.cover,
                          placeholder:
                              (context, url) =>
                                  Container(color: AppColors.background),
                          errorWidget:
                              (context, url, error) =>
                                  _buildPlaceIconPlaceholder(place?.category),
                        )
                        : _buildPlaceIconPlaceholder(place?.category),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (category.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            category,
                            style: TextStyle(
                              fontSize: 11,
                              color:
                                  isDark
                                      ? AppColors.textSecondary
                                      : const Color(0xFF4B5563),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      const Spacer(),
                      Row(
                        children: [
                          _WishlistVoteChip(
                            count: yesVotes,
                            icon: Icons.thumb_up_alt_outlined,
                            isSelected: myVote == true,
                            selectedColor: Colors.blue,
                            onTap: () => _voteOnWishlistPlace(item.id, true),
                          ),
                          const SizedBox(width: 6),
                          _WishlistVoteChip(
                            count: noVotes,
                            icon: Icons.thumb_down_alt_outlined,
                            isSelected: myVote == false,
                            selectedColor: Colors.red,
                            onTap: () => _voteOnWishlistPlace(item.id, false),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (place != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      place.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  if (meta.memo.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      meta.memo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScheduleHeader extends StatelessWidget {
  final bool isEditMode;
  final bool isViewer;
  final VoidCallback onToggleEdit;
  final VoidCallback onAddSchedule;

  const _ScheduleHeader({
    required this.isEditMode,
    required this.isViewer,
    required this.onToggleEdit,
    required this.onAddSchedule,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      color: colors.surface,
      child: Row(
        children: [
          Expanded(
            child: Text(
              isEditMode ? '일정 순서 변경' : '시간별 타임라인',
              style: TextStyle(
                fontSize: 18,
                color: colors.textPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (!isViewer) ...[
            TextButton(
              onPressed: onToggleEdit,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 32),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                foregroundColor: colors.primary,
                backgroundColor:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F4FD),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(isEditMode ? '완료' : '순서 변경'),
            ),
          ],
        ],
      ),
    );
  }
}

class _DateSelector extends StatelessWidget {
  final List<DateTime> days;
  final String selectedDate;
  final ValueChanged<String> onSelect;

  const _DateSelector({
    required this.days,
    required this.selectedDate,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWishlistSelected = selectedDate == 'wishlist';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // 1. 위시리스트 (가고 싶은 곳) 칩
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                onTap: () => onSelect('wishlist'),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 78),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color:
                        isWishlistSelected
                            ? colors.primary
                            : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.favorite,
                        color:
                            isWishlistSelected
                                ? Colors.white
                                : (isDark
                                    ? Colors.red.shade300
                                    : Colors.red.shade400),
                        size: 11,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '가고 싶은 곳',
                        style: TextStyle(
                          color:
                              isWishlistSelected
                                  ? Colors.white
                                  : colors.textSecondary,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // 2. 날짜 칩들
            ...days.map((day) {
              final key = dateKey(day);
              final selected = key == selectedDate;
              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: InkWell(
                  onTap: () => onSelect(key),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 54),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? colors.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          weekdayKo(day),
                          style: TextStyle(
                            color: selected ? Colors.white : colors.textLight,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${day.day}', // 월은 뺌
                          style: TextStyle(
                            color:
                                selected ? Colors.white : colors.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ],
        ),
      ),
    );
  }
}

class _EditScheduleList extends StatelessWidget {
  final List<DateTime> days;
  final List<ScheduleItem> schedules;
  final String tripStartDate;
  final void Function(String day, int oldIndex, int newIndex) onReorder;
  final Widget Function(ScheduleItem item, int index, int total, String day)
  itemBuilder;

  const _EditScheduleList({
    required this.days,
    required this.schedules,
    required this.tripStartDate,
    required this.onReorder,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children:
          days.map((date) {
            final day = dateKey(date);
            final dayItems =
                schedules
                    .where((item) => item.status == 'confirmed')
                    .where(
                      (item) => scheduleDateKey(item, tripStartDate) == day,
                    )
                    .toList()
                  ..sort(
                    (left, right) => left.sortOrder.compareTo(right.sortOrder),
                  );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 0, 8),
                  child: Text(
                    '${date.month}/${date.day} (${weekdayKo(date)})',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                if (dayItems.isEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.border,
                        style: BorderStyle.solid,
                      ),
                    ),
                    child: const Center(
                      child: Text(
                        '-',
                        style: TextStyle(color: AppColors.textLight),
                      ),
                    ),
                  )
                else
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: true,
                    itemCount: dayItems.length,
                    onReorder:
                        (oldIndex, newIndex) =>
                            onReorder(day, oldIndex, newIndex),
                    itemBuilder:
                        (context, index) => itemBuilder(
                          dayItems[index],
                          index,
                          dayItems.length,
                          day,
                        ),
                  ),
              ],
            );
          }).toList(),
    );
  }
}

class _EmptyScheduleState extends StatelessWidget {
  final bool canAdd;
  final VoidCallback onAdd;
  final bool isWishlist;

  const _EmptyScheduleState({
    required this.canAdd,
    required this.onAdd,
    this.isWishlist = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F4FD),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Icon(
                isWishlist
                    ? Icons.favorite_outline
                    : Icons.calendar_today_outlined,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isWishlist ? '등록된 가고싶은 곳이 없습니다' : '등록된 일정이 없습니다',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isWishlist ? '가고싶은 장소를 추가하고 투표를 시작해보세요.' : '첫 번째 일정을 추가해보세요.',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            if (canAdd) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded),
                label: Text(isWishlist ? '가고싶은 곳 추가' : '일정 추가'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(140, 48),
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class GooglePlaceInfo {
  final String name;
  final String address;
  final double lat;
  final double lng;
  final String category;
  final String? photoName;
  final String? coverImage;

  GooglePlaceInfo({
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
    required this.category,
    this.photoName,
    this.coverImage,
  });
}

class _WishlistVoteChip extends StatelessWidget {
  final int count;
  final IconData icon;
  final bool isSelected;
  final Color selectedColor;
  final VoidCallback onTap;

  const _WishlistVoteChip({
    required this.count,
    required this.icon,
    required this.isSelected,
    required this.selectedColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = isSelected ? selectedColor : AppColors.textSecondary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 32),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? selectedColor.withAlpha(22)
                  : (isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color:
                isSelected
                    ? selectedColor
                    : (isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

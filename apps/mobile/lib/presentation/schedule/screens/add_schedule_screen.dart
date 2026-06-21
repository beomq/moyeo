import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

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

class AddScheduleDialog extends ConsumerStatefulWidget {
  final String tripId;
  final String initialDay; // YYYY-MM-DD format or 'wishlist'

  const AddScheduleDialog({
    super.key,
    required this.tripId,
    required this.initialDay,
  });

  @override
  ConsumerState<AddScheduleDialog> createState() => _AddScheduleDialogState();
}

class _AddScheduleDialogState extends ConsumerState<AddScheduleDialog> {
  final _titleController = TextEditingController();
  final _googleSearchController = TextEditingController();
  final _memoController = TextEditingController();

  String _selectedCategory = 'etc';
  String? _pickedAmpm = '오전';
  String? _pickedHour;
  String? _pickedMinute;

  List<dynamic> _searchResults = [];
  bool _isSearching = false;
  GooglePlaceInfo? _linkedGooglePlace;

  final List<String> _ampmList = ['오전', '오후'];
  final List<String> _hourList = List.generate(
    12,
    (i) => (i + 1).toString().padLeft(2, '0'),
  );
  final List<String> _minuteList = List.generate(
    12,
    (i) => (i * 5).toString().padLeft(2, '0'),
  );

  final Map<String, String> _categoryLabels = {
    'restaurant': '식당',
    'cafe': '카페',
    'accommodation': '숙소',
    'landmark': '관광지',
    'shopping': '쇼핑',
    'airport': '공항',
    'transport': '교통',
    'etc': '기타 (자유 일정)',
  };

  @override
  void dispose() {
    _titleController.dispose();
    _googleSearchController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  InputDecoration _inputDeco(String hintText) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      filled: true,
      fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
      hintText: hintText,
      hintStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }

  InputDecoration _timeInputDeco() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      filled: true,
      fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    );
  }

  String _buildScheduleDateTime(
    String day,
    String? ampm,
    String? hour,
    String? min,
  ) {
    if (ampm == null || hour == null || min == null) {
      return "${day}T00:00:00+09:00";
    }
    int hh = int.parse(hour);
    if (ampm == "오후" && hh < 12) {
      hh += 12;
    } else if (ampm == "오전" && hh == 12) {
      hh = 0;
    }
    final timeStr = "${hh.toString().padLeft(2, '0')}:${min.padLeft(2, '0')}";
    return "${day}T$timeStr:00+09:00";
  }

  Future<void> _saveSchedule(TripWorkspace workspace) async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('장소 이름을 입력해주세요.')));
      return;
    }

    final client = Supabase.instance.client;
    final currentUserId = client.auth.currentUser?.id;
    if (currentUserId == null) return;

    final isWishlist = widget.initialDay == 'wishlist';
    final targetDay = isWishlist ? workspace.trip.startDate : widget.initialDay;

    final startAt = _buildScheduleDateTime(
      targetDay,
      _pickedAmpm,
      _pickedHour,
      _pickedMinute,
    );

    final confirmedDaySchedules =
        isWishlist
            ? []
            : workspace.schedules
                .where(
                  (s) =>
                      s.status == 'confirmed' &&
                      s.startAt.startsWith(widget.initialDay),
                )
                .toList();

    try {
      String? finalPlaceId;

      if (_linkedGooglePlace != null) {
        String coverUrl = '';
        if (_linkedGooglePlace!.photoName != null) {
          coverUrl = Config.googlePlacesPhotoProxyPath(
            _linkedGooglePlace!.photoName!,
            maxWidthPx: 800,
          );
        } else if (_linkedGooglePlace!.coverImage != null) {
          coverUrl = _linkedGooglePlace!.coverImage!;
        }
        final memo = coverUrl.isNotEmpty ? '[coverImage: $coverUrl]' : '';

        final newPlaceResponse =
            await client
                .from('places')
                .insert({
                  'trip_id': widget.tripId,
                  'name': _linkedGooglePlace!.name,
                  'address': _linkedGooglePlace!.address,
                  'lat': _linkedGooglePlace!.lat,
                  'lng': _linkedGooglePlace!.lng,
                  'category': _linkedGooglePlace!.category,
                  'memo': memo,
                  'created_by': currentUserId,
                })
                .select('id')
                .single();
        finalPlaceId = newPlaceResponse['id'] as String;
      }

      await client.from('schedules').insert({
        'trip_id': widget.tripId,
        'title': title,
        'description': jsonEncode({
          'memo': _memoController.text.trim(),
          'links': [],
        }),
        'start_at': startAt,
        'end_at': startAt,
        'sort_order': isWishlist ? 1 : confirmedDaySchedules.length + 1,
        'created_by': currentUserId,
        'status': isWishlist ? 'wishlist' : 'confirmed',
        'place_id': finalPlaceId,
      });

      await ref
          .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
          .loadWorkspace(widget.tripId);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('일정이 등록되었습니다.')));
        Navigator.pop(context);
      }
    } catch (e) {
      debugPrint('일정 등록 오류: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '일정 등록 실패: ${e is PostgrestException ? e.message : e}',
            ),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return workspaceState.when(
      initial:
          () => const Dialog(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      loading:
          () => const Dialog(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      error:
          (msg) => Dialog(
            child: Padding(
              padding: EdgeInsets.all(24.0),
              child: Center(child: Text(msg)),
            ),
          ),
      success: (workspace) {
        final isWishlist = widget.initialDay == 'wishlist';
        return Dialog(
          backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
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
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(
                                Icons.calendar_month,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  isWishlist
                                      ? '가고 싶은 곳 등록'
                                      : '일정 등록 (${widget.initialDay.substring(5)})',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.textPrimary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color:
                                  isDark
                                      ? const Color(0xFF1E1E24)
                                      : const Color(0xFFF1F5F9),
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
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              '장소 이름 (필수)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _titleController,
                              decoration: _inputDeco(
                                '장소명을 직접 입력하거나 아래 검색을 이용하세요.',
                              ),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color:
                                    isDark
                                        ? const Color(0xFF1E1E24)
                                        : Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color:
                                      isDark
                                          ? const Color(0xFF2A2A38)
                                          : Colors.grey.shade100,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const Text(
                                    '구글맵 장소 연동 (선택)',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: _googleSearchController,
                                          decoration: _inputDeco(
                                            '예: 야끼니꾸, 온천, 신사 등...',
                                          ),
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      ElevatedButton(
                                        onPressed:
                                            _isSearching
                                                ? null
                                                : () async {
                                                  final query =
                                                      _googleSearchController
                                                          .text
                                                          .trim();
                                                  if (query.isEmpty) return;

                                                  final prefix =
                                                      workspace.trip.title
                                                          .replaceAll(
                                                            RegExp(
                                                              r'\s*여행\s*$',
                                                            ),
                                                            '',
                                                          )
                                                          .trim();

                                                  setState(() {
                                                    _isSearching = true;
                                                    _searchResults = [];
                                                  });

                                                  final searchQuery =
                                                      prefix.isNotEmpty &&
                                                              !query.startsWith(
                                                                prefix,
                                                              )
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
                                                          body: {
                                                            'query':
                                                                searchQuery,
                                                          },
                                                          headers: {
                                                            'Content-Type':
                                                                'application/json',
                                                          },
                                                        );

                                                    if (response.data != null &&
                                                        response.data['results'] !=
                                                            null) {
                                                      if (!mounted) return;
                                                      setState(() {
                                                        _searchResults =
                                                            response.data['results']
                                                                as List<
                                                                  dynamic
                                                                >;
                                                      });
                                                    }
                                                  } catch (e) {
                                                    if (context.mounted) {
                                                      ScaffoldMessenger.of(
                                                        context,
                                                      ).showSnackBar(
                                                        SnackBar(
                                                          content: Text(
                                                            '장소 검색 실패: $e',
                                                          ),
                                                        ),
                                                      );
                                                    }
                                                  } finally {
                                                    if (mounted) {
                                                      setState(() {
                                                        _isSearching = false;
                                                      });
                                                    }
                                                  }
                                                },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.primary,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          elevation: 0,
                                        ),
                                        child:
                                            _isSearching
                                                ? const SizedBox(
                                                  width: 14,
                                                  height: 14,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.white,
                                                      ),
                                                )
                                                : const Text(
                                                  '검색',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                      ),
                                    ],
                                  ),
                                  if (_searchResults.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      constraints: const BoxConstraints(
                                        maxHeight: 150,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            isDark
                                                ? const Color(0xFF1E1E24)
                                                : const Color(0xFFF9FAFB),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color:
                                              isDark
                                                  ? const Color(0xFF2E2E38)
                                                  : const Color(0xFFE2E8F0),
                                        ),
                                      ),
                                      child: ListView.separated(
                                        shrinkWrap: true,
                                        itemCount: _searchResults.length,
                                        separatorBuilder:
                                            (context, index) => Divider(
                                              height: 1,
                                              color:
                                                  isDark
                                                      ? const Color(0xFF2E2E38)
                                                      : const Color(0xFFE2E8F0),
                                            ),
                                        itemBuilder: (context, index) {
                                          final item = _searchResults[index];
                                          final photoName =
                                              item['photoName'] as String?;
                                          final coverImage =
                                              item['coverImage'] ?? '';
                                          final finalPhoto =
                                              photoName != null
                                                  ? Config.googlePlacesPhotoUrl(
                                                    photoName,
                                                  )
                                                  : coverImage;

                                          return ListTile(
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 2,
                                                ),
                                            leading: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              child: CachedNetworkImage(
                                                imageUrl: finalPhoto,
                                                width: 36,
                                                height: 36,
                                                fit: BoxFit.cover,
                                                errorWidget:
                                                    (
                                                      context,
                                                      url,
                                                      err,
                                                    ) => Container(
                                                      width: 36,
                                                      height: 36,
                                                      color:
                                                          isDark
                                                              ? const Color(
                                                                0xFF1E1E24,
                                                              )
                                                              : Colors
                                                                  .grey
                                                                  .shade200,
                                                      child: Icon(
                                                        Icons.place_outlined,
                                                        size: 16,
                                                        color:
                                                            isDark
                                                                ? const Color(
                                                                  0xFF6B6B80,
                                                                )
                                                                : Colors.grey,
                                                      ),
                                                    ),
                                              ),
                                            ),
                                            title: Text(
                                              item['name'] ?? '',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            subtitle: Text(
                                              item['address'] ?? '',
                                              style: const TextStyle(
                                                fontSize: 10,
                                                color: AppColors.textSecondary,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            onTap: () {
                                              setState(() {
                                                _titleController.text =
                                                    item['name'] ?? '';
                                                if (_categoryLabels.containsKey(
                                                  item['category'],
                                                )) {
                                                  _selectedCategory =
                                                      item['category'];
                                                }
                                                _linkedGooglePlace =
                                                    GooglePlaceInfo(
                                                      name: item['name'] ?? '',
                                                      address:
                                                          item['address'] ?? '',
                                                      lat:
                                                          (item['lat'] as num)
                                                              .toDouble(),
                                                      lng:
                                                          (item['lng'] as num)
                                                              .toDouble(),
                                                      category:
                                                          item['category'] ??
                                                          'etc',
                                                      photoName:
                                                          item['photoName']
                                                              as String?,
                                                      coverImage:
                                                          item['coverImage']
                                                              as String?,
                                                    );
                                                _searchResults = [];
                                              });
                                            },
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              '분류 카테고리',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            CustomDropdownFormField<String>(
                              value: _selectedCategory,
                              decoration: _inputDeco(''),
                              items:
                                  _categoryLabels.entries.map((e) {
                                    return DropdownMenuItem<String>(
                                      value: e.key,
                                      child: Text(
                                        e.value,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    );
                                  }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() {
                                    _selectedCategory = val;
                                  });
                                }
                              },
                            ),
                            const SizedBox(height: 16),
                            if (!isWishlist) ...[
                              const Text(
                                '시간 설정 (선택)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedAmpm,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      iconSize: 14,
                                      items:
                                          _ampmList
                                              .map(
                                                (e) =>
                                                    DropdownMenuItem<String?>(
                                                      value: e,
                                                      child: Text(
                                                        e,
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                        ),
                                                      ),
                                                    ),
                                              )
                                              .toList(),
                                      onChanged:
                                          (val) =>
                                              setState(() => _pickedAmpm = val),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedHour,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      iconSize: 14,
                                      hint: const Text(
                                        '시',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      items: [
                                        const DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text(
                                            '시',
                                            style: TextStyle(fontSize: 11),
                                          ),
                                        ),
                                        ..._hourList.map(
                                          (e) => DropdownMenuItem<String?>(
                                            value: e,
                                            child: Text(
                                              e,
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged:
                                          (val) =>
                                              setState(() => _pickedHour = val),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: CustomDropdownFormField<String?>(
                                      value: _pickedMinute,
                                      decoration: _timeInputDeco(),
                                      buttonPadding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      iconSize: 14,
                                      hint: const Text(
                                        '분',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      items: [
                                        const DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text(
                                            '분',
                                            style: TextStyle(fontSize: 11),
                                          ),
                                        ),
                                        ..._minuteList.map(
                                          (e) => DropdownMenuItem<String?>(
                                            value: e,
                                            child: Text(
                                              e,
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged:
                                          (val) => setState(
                                            () => _pickedMinute = val,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                '* 세 항목을 모두 지정하면 시간이 설정됩니다. 미지정 시 하루 일정으로 등록됩니다.',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            const Text(
                              '상세 메모',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _memoController,
                              maxLines: 3,
                              decoration: _inputDeco('일정에 대한 추가 메모...'),
                              style: const TextStyle(fontSize: 13),
                            ),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        backgroundColor: AppColors.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () => _saveSchedule(workspace),
                      icon: const Icon(
                        Icons.check,
                        color: Colors.white,
                        size: 16,
                      ),
                      label: const Text(
                        '등록 완료',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class AddScheduleScreen extends StatelessWidget {
  final String tripId;
  final String initialDay;

  const AddScheduleScreen({
    super.key,
    required this.tripId,
    required this.initialDay,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: AddScheduleDialog(tripId: tripId, initialDay: initialDay),
    );
  }
}

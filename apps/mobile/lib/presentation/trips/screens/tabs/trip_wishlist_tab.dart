import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/constants.dart';
import '../../viewmodels/trip_workspace_viewmodel.dart';
import '../../viewmodels/shopping_list_viewmodel.dart';
import '../../viewmodels/trip_dashboard_viewmodel.dart';
import '../../widgets/schedule_ui_helpers.dart';
import '../../../../core/util/currency_util.dart';
import '../../../../core/util/result.dart';
import '../../../common_widgets/custom_dropdown.dart';

class TripWishlistTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripWishlistTab({super.key, required this.workspace});

  @override
  ConsumerState<TripWishlistTab> createState() => _TripWishlistTabState();
}

class _TripWishlistTabState extends ConsumerState<TripWishlistTab> {
  String _viewMode = 'places'; // 'places' or 'shopping'
  String? _currentUserId;
  late bool _isViewer;
  bool _requestedPhotoRefresh = false;

  // Shopping Category States
  String _selectedShoppingCategory = '전체';
  final List<String> _shoppingCategories = [
    '전체',
    '주류',
    '화장품',
    '식품',
    '전자제품',
    '패션',
    '기타',
  ];

  @override
  void initState() {
    super.initState();
    _currentUserId = Supabase.instance.client.auth.currentUser?.id;
    _updateRoles();
    _initShoppingList();
    _ensurePhotosLoaded();
  }

  @override
  void didUpdateWidget(covariant TripWishlistTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace != widget.workspace) {
      _currentUserId = Supabase.instance.client.auth.currentUser?.id;
      _updateRoles();
      _ensurePhotosLoaded();
    }
    if (oldWidget.workspace.shoppingItems != widget.workspace.shoppingItems) {
      _initShoppingList();
    }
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
    _isViewer = member.role == 'viewer';
  }

  void _initShoppingList() {
    Future.microtask(() {
      ref
          .read(
            shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(widget.workspace.shoppingItems);
    });
  }

  // Shopping Categories Helpers
  String _getShoppingCategoryName(String cat) {
    switch (cat) {
      case 'alcohol':
        return '주류';
      case 'electronics':
        return '전자제품';
      case 'fashion':
        return '패션';
      case 'food':
        return '식품';
      case 'cosmetics':
        return '화장품';
      case 'etc':
      default:
        return '기타';
    }
  }

  String _getShoppingCategoryKey(String catName) {
    switch (catName) {
      case '주류':
        return 'alcohol';
      case '전자제품':
        return 'electronics';
      case '패션':
        return 'fashion';
      case '식품':
        return 'food';
      case '화장품':
        return 'cosmetics';
      case '기타':
      default:
        return 'etc';
    }
  }

  // Vote handlers
  Future<void> _voteOnWishlistPlace(String scheduleId, bool vote) async {
    final client = Supabase.instance.client;
    final userId = _currentUserId;
    if (userId == null) return;

    try {
      final existing =
          await client
              .from('schedule_votes')
              .select('id')
              .eq('schedule_id', scheduleId)
              .eq('user_id', userId)
              .maybeSingle();

      if (existing != null) {
        await client
            .from('schedule_votes')
            .update({'vote': vote})
            .eq('id', existing['id']);
      } else {
        await client.from('schedule_votes').upsert({
          'trip_id': widget.workspace.trip.id,
          'schedule_id': scheduleId,
          'user_id': userId,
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
        ).showSnackBar(SnackBar(content: Text('투표 업데이트 실패: $e')));
      }
    }
  }

  Future<void> _deleteWishlistPlace(String scheduleId) async {
    final client = Supabase.instance.client;
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('가고싶은 장소 삭제'),
            content: const Text('이 장소를 위시리스트에서 삭제하시겠습니까?'),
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
        await client.from('schedules').delete().eq('id', scheduleId);
        await ref
            .read(
              tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
            )
            .loadWorkspace(widget.workspace.trip.id);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('삭제 실패: $e')));
        }
      }
    }
  }

  String _getMemberName(String userId) {
    final member =
        widget.workspace.members.where((m) => m.id == userId).firstOrNull;
    return member?.name ?? '알 수 없는 멤버';
  }

  // Add Wishlist Place BottomSheet
  void _showAddWishlistPlaceDialog() {
    final searchController = TextEditingController();
    final nameController = TextEditingController();
    final addressController = TextEditingController();
    final memoController = TextEditingController();
    PlaceCategory selectedCategory = PlaceCategory.etc;

    bool isSearchingGoogle = false;
    List<dynamic> googleSearchResults = [];
    Map<String, dynamic>? selectedGooglePlace;

    final prefix =
        widget.workspace.trip.title.replaceAll(RegExp(r'\s*여행\s*$'), '').trim();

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
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            child: StatefulBuilder(
              builder: (modalContext, setModalState) {
                InputDecoration inputDeco(String label, String hint) {
                  return InputDecoration(
                    filled: true,
                    fillColor:
                        isDark
                            ? const Color(0xFF1E1E24)
                            : const Color(0xFFF9FAFB),
                    labelText: label,
                    hintText: hint,
                    labelStyle: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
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

                return Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              '가고싶은 장소 추가',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.pop(modalContext),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFF1F5F9),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  size: 18,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // 1. Google Places Search Area
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: searchController,
                                style: const TextStyle(fontSize: 13),
                                decoration: inputDeco(
                                  '장소 검색 (구글맵 연동)',
                                  '예: 오사카성, 야끼니꾸...',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                elevation: 0,
                              ),
                              onPressed:
                                  isSearchingGoogle
                                      ? null
                                      : () async {
                                        final trimmedQuery =
                                            searchController.text.trim();
                                        if (trimmedQuery.isEmpty) return;

                                        setModalState(() {
                                          isSearchingGoogle = true;
                                          googleSearchResults = [];
                                          selectedGooglePlace = null;
                                        });

                                        final searchQuery =
                                            prefix.isNotEmpty &&
                                                    !trimmedQuery.startsWith(
                                                      prefix,
                                                    )
                                                ? '$prefix $trimmedQuery'
                                                : trimmedQuery;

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
                                              response.data['results'] !=
                                                  null) {
                                            setModalState(() {
                                              googleSearchResults =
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
                                            isSearchingGoogle = false;
                                          });
                                        }
                                      },
                              child:
                                  isSearchingGoogle
                                      ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                      : const Icon(
                                        Icons.search_rounded,
                                        size: 20,
                                      ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // 2. Google Places Candidates
                        if (googleSearchResults.isNotEmpty &&
                            selectedGooglePlace == null) ...[
                          Container(
                            constraints: const BoxConstraints(maxHeight: 180),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF9FAFB),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: googleSearchResults.length,
                              separatorBuilder:
                                  (context, idx) => const Divider(
                                    height: 1,
                                    color: Color(0xFFE2E8F0),
                                  ),
                              itemBuilder: (context, idx) {
                                final item =
                                    googleSearchResults[idx]
                                        as Map<String, dynamic>;
                                final name = item['name'] ?? '';
                                final address = item['address'] ?? '';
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
                                    name,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: Text(
                                    address,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textSecondary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap: () {
                                    setModalState(() {
                                      selectedGooglePlace = item;
                                      nameController.text = name;
                                      addressController.text = address;

                                      final catStr = item['category'] ?? 'etc';
                                      for (var cat in PlaceCategory.values) {
                                        if (cat.name == catStr) {
                                          selectedCategory = cat;
                                          break;
                                        }
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // 3. Selected Google Place Preview Card
                        if (selectedGooglePlace != null) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withOpacity(0.05),
                              border: Border.all(
                                color: AppColors.primary,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.check_circle_outline_rounded,
                                  color: AppColors.primary,
                                  size: 24,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        selectedGooglePlace!['name'] ?? '',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        selectedGooglePlace!['address'] ?? '',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textSecondary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    setModalState(() {
                                      selectedGooglePlace = null;
                                    });
                                  },
                                  child: const Text(
                                    '변경',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        TextField(
                          controller: nameController,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: inputDeco('장소 이름 *', '장소 이름을 입력하세요.'),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: addressController,
                          style: const TextStyle(fontSize: 13),
                          decoration: inputDeco('장소 주소 (선택)', '예: 오사카시 주오구...'),
                        ),
                        const SizedBox(height: 12),
                        CustomDropdownFormField<PlaceCategory>(
                          value: selectedCategory,
                          decoration: inputDeco('카테고리', ''),
                          items:
                              PlaceCategory.values
                                  .map(
                                    (cat) => DropdownMenuItem(
                                      value: cat,
                                      child: Text(
                                        cat.label,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setModalState(() {
                                selectedCategory = val;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: memoController,
                          style: const TextStyle(fontSize: 13),
                          maxLines: 2,
                          decoration: inputDeco(
                            '장소 상세 메모 / 링크',
                            '메모나 관련 링크를 적어보세요...',
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          onPressed: () async {
                            final name = nameController.text.trim();
                            if (name.isEmpty) return;

                            Navigator.pop(modalContext);

                            double lat = 0.0;
                            double lng = 0.0;
                            String finalMemo = memoController.text.trim();

                            if (selectedGooglePlace != null) {
                              lat =
                                  (selectedGooglePlace!['lat'] as num)
                                      .toDouble();
                              lng =
                                  (selectedGooglePlace!['lng'] as num)
                                      .toDouble();

                              final photoName =
                                  selectedGooglePlace!['photoName'] as String?;
                              if (photoName != null && photoName.isNotEmpty) {
                                final coverUrl =
                                    '/api/places/photo?name=${Uri.encodeComponent(photoName)}';
                                finalMemo =
                                    '[coverImage: $coverUrl]\n$finalMemo';
                              } else {
                                final coverImage =
                                    selectedGooglePlace!['coverImage']
                                        as String?;
                                if (coverImage != null &&
                                    coverImage.isNotEmpty) {
                                  finalMemo =
                                      '[coverImage: $coverImage]\n$finalMemo';
                                }
                              }
                            }

                            await _addWishlistPlace(
                              name: name,
                              address: addressController.text.trim(),
                              category: selectedCategory,
                              memo: finalMemo,
                              lat: lat,
                              lng: lng,
                            );
                          },
                          child: const Text(
                            '장소 등록 완료',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
    );
  }

  Future<void> _addWishlistPlace({
    required String name,
    required String address,
    required PlaceCategory category,
    required String memo,
    required double lat,
    required double lng,
  }) async {
    final client = Supabase.instance.client;
    final tripId = widget.workspace.trip.id;
    final userId = _currentUserId;
    if (userId == null) return;

    try {
      // 1. places 테이블 인서트
      final placeRow =
          await client
              .from('places')
              .insert({
                'trip_id': tripId,
                'name': name,
                'address': address.isEmpty ? null : address,
                'lat': lat,
                'lng': lng,
                'category': category.name,
                'memo': memo.isEmpty ? null : memo,
                'is_wishlist': true,
                'created_by': userId,
              })
              .select('id')
              .single();

      final newPlaceId = placeRow['id'] as String;

      // 2. schedules 테이블 인서트
      final tripRow =
          await client
              .from('trips')
              .select('start_date')
              .eq('id', tripId)
              .single();
      final startDate = tripRow['start_date'] as String;
      final startAt = '${startDate}T00:00:00+09:00';

      final desc = jsonEncode({'memo': memo, 'links': const []});

      await client.from('schedules').insert({
        'trip_id': tripId,
        'place_id': newPlaceId,
        'title': name,
        'description': desc,
        'start_at': startAt,
        'end_at': startAt,
        'sort_order': 1,
        'created_by': userId,
        'status': 'wishlist',
      });

      await ref
          .read(tripWorkspaceViewModelProvider(tripId).notifier)
          .loadWorkspace(tripId);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('가고싶은 장소가 성공적으로 추가되었습니다.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('장소 추가 실패: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.background,
      child: Column(
        children: [
          // 1. 세그먼트 토글 바 (가고싶은 장소 / 사고싶은 물건)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 8.0),
            padding: const EdgeInsets.all(4.0),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _viewMode = 'places';
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color:
                            _viewMode == 'places'
                                ? Colors.white
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow:
                            _viewMode == 'places'
                                ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                                : null,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '가고싶은 장소',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              _viewMode == 'places'
                                  ? FontWeight.w900
                                  : FontWeight.bold,
                          color:
                              _viewMode == 'places'
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _viewMode = 'shopping';
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color:
                            _viewMode == 'shopping'
                                ? Colors.white
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow:
                            _viewMode == 'shopping'
                                ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                                : null,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '사고싶은 물건',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              _viewMode == 'shopping'
                                  ? FontWeight.w900
                                  : FontWeight.bold,
                          color:
                              _viewMode == 'shopping'
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 상단 제어 바 (공유된 정보 및 추가 버튼)
          if (!_isViewer)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _viewMode == 'places'
                        ? '가고싶은 장소 (${widget.workspace.schedules.where((s) => s.status == 'wishlist').length}개)'
                        : '쇼핑 아이템 (${ref.watch(shoppingListViewModelProvider(widget.workspace.trip.id)).length}개)',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      if (_viewMode == 'places') {
                        _showAddWishlistPlaceDialog();
                      } else {
                        _showAddShoppingItemDialog(context);
                      }
                    },
                    icon: Icon(
                      _viewMode == 'places'
                          ? Icons.add_location_alt_outlined
                          : Icons.add_shopping_cart_outlined,
                      size: 16,
                      color: AppColors.primary,
                    ),
                    label: Text(
                      _viewMode == 'places' ? '장소 추가' : '물건 추가',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      backgroundColor: AppColors.primary.withValues(
                        alpha: 0.08,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            const SizedBox(height: 8),

          // 2. 바디 영역
          Expanded(
            child:
                _viewMode == 'places'
                    ? _buildWishlistPlacesBody()
                    : _buildShoppingItemsBody(),
          ),
        ],
      ),
    );
  }

  // Wishlist Places Body
  Widget _buildWishlistPlacesBody() {
    final wishlistSchedules =
        widget.workspace.schedules
            .where((s) => s.status == 'wishlist')
            .toList();

    if (wishlistSchedules.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.map_outlined, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 12),
            const Text(
              '가고싶은 장소가 없습니다.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 6),
            const Text(
              '상단 "+ 장소 추가" 버튼으로 가고싶은 장소를 추가하고\n팀원들과 좋아요 투표를 진행해 보세요!',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textLight, fontSize: 12),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: wishlistSchedules.length,
      itemBuilder: (context, index) {
        final schedule = wishlistSchedules[index];
        final linkedPlace =
            schedule.placeId != null
                ? widget.workspace.places
                    .where((p) => p.id == schedule.placeId)
                    .firstOrNull
                : null;

        final displayMemo = parseScheduleMeta(schedule.description).memo;

        final scheduleVotes =
            widget.workspace.scheduleVotes
                .where((v) => v.scheduleId == schedule.id)
                .toList();
        final yesVotes = scheduleVotes.where((v) => v.vote).length;
        final noVotes = scheduleVotes.where((v) => !v.vote).length;
        final myVote =
            scheduleVotes
                .where((v) => v.userId == _currentUserId)
                .firstOrNull
                ?.vote;

        final schedulePhotos = widget.workspace.photos.where(
          (p) => p.scheduleId == schedule.id,
        );
        final firstPhoto = schedulePhotos.isEmpty ? null : schedulePhotos.first;

        // 업로드 사진을 먼저 쓰고, 없으면 장소 커버/구글 플레이스 프록시를 사용한다.
        String? placeImageUrl;
        if (firstPhoto != null) {
          placeImageUrl =
              firstPhoto.thumbnailUrl.isNotEmpty
                  ? firstPhoto.thumbnailUrl
                  : firstPhoto.displayUrl;
        } else if (linkedPlace != null) {
          final memo = linkedPlace.memo;
          String rawCover = '';
          if (memo.startsWith('[coverImage:')) {
            final match = RegExp(
              r'^\[coverImage:\s*([^\]]+)\]',
            ).firstMatch(memo);
            if (match != null) {
              rawCover = match.group(1) ?? '';
            }
          }

          if (rawCover.isNotEmpty) {
            if (rawCover.startsWith('http') || rawCover.startsWith('file://')) {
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
                'https://cxtswiucbejfbiycotss.supabase.co/functions/v1/google-places?action=photo&name=${Uri.encodeComponent(linkedPlace.name)}';
          }
        }

        return GestureDetector(
          onTap:
              () => context.push(
                '/trips/${widget.workspace.trip.id}/schedule/${schedule.id}',
              ),
          child: Card(
            elevation: 0,
            color: Colors.white,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Colors.grey.shade100),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. 좌측 썸네일 이미지 영역
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 70,
                      height: 70,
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
                                        _buildPlaceIconPlaceholder(
                                          linkedPlace?.category,
                                        ),
                              )
                              : _buildPlaceIconPlaceholder(
                                linkedPlace?.category,
                              ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // 2. 우측 텍스트 및 상세 영역
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (linkedPlace != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  PlaceCategory.values
                                      .firstWhere(
                                        (c) => c.name == linkedPlace.category,
                                        orElse: () => PlaceCategory.etc,
                                      )
                                      .label,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            const SizedBox(width: 8),
                            Text(
                              '추가: ${_getMemberName(schedule.createdBy)}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textLight,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          schedule.title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (displayMemo.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            displayMemo,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),

                  // 3. 투표 영역 및 삭제
                  Column(
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _WishlistVoteChip(
                            count: yesVotes,
                            icon: Icons.thumb_up_alt_rounded,
                            isSelected: myVote == true,
                            selectedColor: AppColors.primary,
                            onTap:
                                () => _voteOnWishlistPlace(schedule.id, true),
                          ),
                          const SizedBox(width: 6),
                          _WishlistVoteChip(
                            count: noVotes,
                            icon: Icons.thumb_down_alt_rounded,
                            isSelected: myVote == false,
                            selectedColor: const Color(0xFFEF4444),
                            onTap:
                                () => _voteOnWishlistPlace(schedule.id, false),
                          ),
                        ],
                      ),
                      Text(
                        '참여 ${scheduleVotes.length}명',
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.textLight,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!_isViewer &&
                          (schedule.createdBy == _currentUserId ||
                              _currentUserId ==
                                  widget.workspace.members
                                      .firstWhere(
                                        (m) => m.role == 'owner',
                                        orElse:
                                            () => TripMember(
                                              id: '',
                                              name: '',
                                              role: 'owner',
                                              status: 'accepted',
                                            ),
                                      )
                                      .id)) ...[
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: () => _deleteWishlistPlace(schedule.id),
                          child: const Icon(
                            Icons.delete_outline,
                            color: Colors.grey,
                            size: 18,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // Shopping Items Body
  Widget _buildShoppingItemsBody() {
    final shoppingItems = ref.watch(
      shoppingListViewModelProvider(widget.workspace.trip.id),
    );

    final filteredItems =
        _selectedShoppingCategory == '전체'
            ? shoppingItems
            : shoppingItems
                .where(
                  (item) =>
                      _getShoppingCategoryName(item.category) ==
                      _selectedShoppingCategory,
                )
                .toList();

    final pendingItems =
        filteredItems.where((item) => !item.isPurchased).toList();
    final purchasedItems =
        filteredItems.where((item) => item.isPurchased).toList();

    if (filteredItems.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.shopping_cart_outlined,
              size: 64,
              color: Colors.grey.shade300,
            ),
            const SizedBox(height: 12),
            const Text(
              '쇼핑 아이템이 없습니다.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        // 카테고리 필터 바
        Container(
          height: 50,
          color: Colors.white,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            itemCount: _shoppingCategories.length,
            itemBuilder: (context, index) {
              final cat = _shoppingCategories[index];
              final isSelected = cat == _selectedShoppingCategory;
              return GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedShoppingCategory = cat;
                  });
                },
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color:
                        isSelected ? AppColors.primary : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                      color:
                          isSelected ? Colors.white : AppColors.textSecondary,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (pendingItems.isNotEmpty) ...[
                _buildSectionHeader('사야 할 물건 (${pendingItems.length})'),
                ...pendingItems.map((item) => _buildShoppingCard(item)),
              ],
              if (purchasedItems.isNotEmpty) ...[
                const SizedBox(height: 24),
                _buildSectionHeader('구매 완료 (${purchasedItems.length})'),
                ...purchasedItems.map((item) => _buildShoppingCard(item)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildShoppingCard(ShoppingItem item) {
    final viewModel = ref.read(
      shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
    );
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final userBase = dashboardState.userBaseCurrency;
    final rates = dashboardState.rates;

    // 가격 문자열 구성: 원금액 + (결제통화 != 기준통화 && 환율 있음) 시 기준통화 환산 병기.
    String priceLabel(double price, String currency) {
      final base = CurrencyUtil.formatAmount(price, currency);
      if (currency != userBase && rates != null) {
        final converted = CurrencyUtil.convertToBase(
          amount: price,
          fromCurrency: currency,
          base: userBase,
          rates: rates,
        );
        return '$base (≈ ${CurrencyUtil.formatAmount(converted, userBase)})';
      }
      return base;
    }

    return Dismissible(
      key: Key(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.red.shade400,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) {
        viewModel.deleteItem(item.id);
      },
      child: Card(
        elevation: 0,
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.grey.shade100),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              Checkbox(
                value: item.isPurchased,
                activeColor: AppColors.primary,
                onChanged:
                    _isViewer
                        ? null
                        : (_) {
                          if (item.isPurchased) {
                            viewModel.togglePurchased(item);
                          } else {
                            _showPurchaseCompleteSheet(context, item);
                          }
                        },
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withAlpha(20),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _getShoppingCategoryName(item.category),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color:
                                  item.isPurchased
                                      ? AppColors.textLight
                                      : AppColors.textPrimary,
                              decoration:
                                  item.isPurchased
                                      ? TextDecoration.lineThrough
                                      : null,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (item.memo != null && item.memo!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: Text(
                          item.memo!,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // 가격 정보
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (item.targetPrice != null)
                    Text(
                      '예산: ${priceLabel(item.targetPrice!, item.currency)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  if (item.isPurchased) ...[
                    const SizedBox(height: 2),
                    GestureDetector(
                      onTap:
                          _isViewer
                              ? null
                              : () => _showPriceEditDialog(context, item),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.secondary.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          item.actualPrice != null
                              ? '구매가: ${priceLabel(item.actualPrice!, item.currency)}'
                              : '가격 입력',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.secondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _showAddShoppingItemDialog(BuildContext context) {
    final nameController = TextEditingController();
    final memoController = TextEditingController();
    final priceController = TextEditingController();
    String categoryName = '주류';
    String currency = widget.workspace.trip.baseCurrency;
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
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            child: StatefulBuilder(
              builder: (modalContext, setModalState) {
                InputDecoration inputDeco(String label, String hint) {
                  return InputDecoration(
                    filled: true,
                    fillColor:
                        isDark
                            ? const Color(0xFF1E1E24)
                            : const Color(0xFFF9FAFB),
                    labelText: label,
                    hintText: hint,
                    labelStyle: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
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

                return Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              '새 쇼핑 물건 추가',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.pop(modalContext),
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFF1F5F9),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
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
                          controller: nameController,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: inputDeco(
                            '물건 이름 *',
                            '예: 사케, 돈키호테 과자 등...',
                          ),
                        ),
                        const SizedBox(height: 12),
                        CustomDropdownFormField<String>(
                          value: categoryName,
                          decoration: inputDeco('카테고리', ''),
                          items:
                              _shoppingCategories
                                  .where((c) => c != '전체')
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c,
                                      child: Text(c),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setModalState(() {
                                categoryName = val;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: priceController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: const TextStyle(fontSize: 13),
                                decoration: inputDeco('예산 가격', '예: 2000'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: CustomDropdownFormField<String>(
                                value: currency,
                                decoration: inputDeco('통화', ''),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'JPY',
                                    child: Text('JPY'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'KRW',
                                    child: Text('KRW'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'USD',
                                    child: Text('USD'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'EUR',
                                    child: Text('EUR'),
                                  ),
                                ],
                                onChanged: (val) {
                                  if (val != null) {
                                    setModalState(() {
                                      currency = val;
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: memoController,
                          style: const TextStyle(fontSize: 13),
                          decoration: inputDeco('메모 (선택)', '상세 정보를 기재하세요.'),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          onPressed: () async {
                            final name = nameController.text.trim();
                            if (name.isEmpty) return;

                            final targetPrice = double.tryParse(
                              priceController.text,
                            );
                            final category = _getShoppingCategoryKey(
                              categoryName,
                            );
                            final memo = memoController.text.trim();

                            final result = await ref
                                .read(
                                  shoppingListViewModelProvider(
                                    widget.workspace.trip.id,
                                  ).notifier,
                                )
                                .addItem(
                                  name: name,
                                  category: category,
                                  targetPrice: targetPrice,
                                  currency: currency,
                                  memo: memo.isEmpty ? null : memo,
                                );

                            if (context.mounted) {
                              Navigator.pop(modalContext);
                              result.when(
                                success: (_) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('쇼핑 물건이 추가되었습니다.'),
                                    ),
                                  );
                                },
                                failure: (error) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '추가 실패: ${error.toString()}',
                                      ),
                                    ),
                                  );
                                },
                              );
                            }
                          },
                          child: const Text(
                            '등록하기',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
    );
  }

  void _showPurchaseCompleteSheet(BuildContext context, ShoppingItem item) {
    final priceController = TextEditingController(
      text:
          item.targetPrice != null ? item.targetPrice!.toStringAsFixed(0) : '',
    );
    final viewModel = ref.read(
      shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            24,
            20,
            MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '구매 완료',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${item.name} 실제 산 가격을 입력하면 기준가와 비교됩니다.',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: priceController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: '실제 구매가 (${item.currency})',
                  hintText:
                      item.targetPrice != null
                          ? item.targetPrice!.toStringAsFixed(0)
                          : '9800',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        viewModel.completePurchase(item, null);
                        Navigator.pop(context);
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('가격 없이 완료'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        final price = double.tryParse(priceController.text);
                        viewModel.completePurchase(item, price);
                        Navigator.pop(context);
                      },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('구매 완료'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _showPriceEditDialog(BuildContext context, ShoppingItem item) {
    final priceController = TextEditingController(
      text:
          item.actualPrice != null ? item.actualPrice!.toStringAsFixed(0) : '',
    );

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('${item.name} 실제 구매가'),
          content: TextField(
            controller: priceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '구매 가격 (${item.currency})',
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(
                '취소',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () {
                final price = double.tryParse(priceController.text);
                if (price != null) {
                  ref
                      .read(
                        shoppingListViewModelProvider(
                          widget.workspace.trip.id,
                        ).notifier,
                      )
                      .updateActualPrice(item, price);
                }
                Navigator.pop(context);
              },
              child: const Text(
                '확인',
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPlaceIconPlaceholder(String? category) {
    IconData iconData = Icons.place_outlined;
    if (category != null) {
      switch (category) {
        case 'restaurant':
          iconData = Icons.restaurant_outlined;
          break;
        case 'cafe':
          iconData = Icons.local_cafe_outlined;
          break;
        case 'accommodation':
          iconData = Icons.hotel_outlined;
          break;
        case 'landmark':
          iconData = Icons.landscape_outlined;
          break;
        case 'shopping':
          iconData = Icons.shopping_bag_outlined;
          break;
        case 'airport':
          iconData = Icons.local_airport_outlined;
          break;
        case 'transport':
          iconData = Icons.directions_bus_outlined;
          break;
        case 'etc':
        default:
          iconData = Icons.place_outlined;
          break;
      }
    }
    return Center(child: Icon(iconData, color: AppColors.textLight, size: 24));
  }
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
    final foreground = isSelected ? selectedColor : AppColors.textSecondary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? selectedColor.withAlpha(22) : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? selectedColor : Colors.grey.shade200,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import '../../../../core/config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_borders.dart';
import '../../../../core/constants.dart';

import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_filter_chips.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_item_card.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

class WishlistPlacesContent extends ConsumerStatefulWidget {
  final WorkspaceMemo memo;

  const WishlistPlacesContent({super.key, required this.memo});

  @override
  ConsumerState<WishlistPlacesContent> createState() =>
      _WishlistPlacesContentState();
}

class _WishlistPlacesContentState extends ConsumerState<WishlistPlacesContent> {
  PlaceCategory? _selectedPlaceCategory;
  bool _requestedPhotoRefresh = false;

  String? get _currentUserId => ref.read(currentUserProvider)?.id;

  bool get _isViewer {
    return resolveTripMemberAccess(
      widget.memo.workspace,
      _currentUserId,
    ).isViewer;
  }

  @override
  void initState() {
    super.initState();
    _ensurePhotosLoaded();
  }

  @override
  void didUpdateWidget(covariant WishlistPlacesContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.memo.workspace != widget.memo.workspace) {
      _ensurePhotosLoaded();
    }
  }

  void _ensurePhotosLoaded() {
    if (_requestedPhotoRefresh || widget.memo.workspace.photos.isNotEmpty) {
      return;
    }
    _requestedPhotoRefresh = true;
    Future.microtask(() {
      ref
          .read(
            currentUserTripWorkspaceProvider(
              widget.memo.workspace.trip.id,
            ).notifier,
          )
          .loadWorkspace(widget.memo.workspace.trip.id, includePhotos: true);
    });
  }

  Future<void> _voteOnWishlistPlace(String scheduleId, bool vote) async {
    final userId = _currentUserId;
    if (userId == null) return;

    final result = await ref
        .read(
          tripScheduleViewModelProvider(widget.memo.workspace.trip.id).notifier,
        )
        .setWishlistVote(scheduleId: scheduleId, userId: userId, vote: vote);

    if (!mounted) return;
    result.when(
      success: (_) {},
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString()))),
    );
  }

  Future<void> _deleteWishlistPlace(String scheduleId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('가고 싶은 장소 삭제'),
            content: const Text('이 장소를 목록에서 삭제하시겠습니까?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('취소'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('삭제'),
              ),
            ],
          ),
    );

    if (confirm == true) {
      final result = await ref
          .read(
            tripScheduleViewModelProvider(
              widget.memo.workspace.trip.id,
            ).notifier,
          )
          .deleteSchedule(scheduleId);

      if (!mounted) return;
      result.when(
        success: (_) {},
        failure:
            (error) => ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(error.toString()))),
      );
    }
  }

  void showAddWishlistPlaceDialog() {
    final searchController = TextEditingController();
    final nameController = TextEditingController();
    final addressController = TextEditingController();
    final memoController = TextEditingController();
    PlaceCategory selectedCategory = PlaceCategory.etc;

    bool isSearchingGoogle = false;
    List<dynamic> googleSearchResults = [];
    Map<String, dynamic>? selectedGooglePlace;

    final prefix =
        widget.memo.workspace.trip.title
            .replaceAll(RegExp(r'\s*여행\s*$'), '')
            .trim();

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        final colors = AppColors.of(dialogContext);
        return Dialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: AppDecorations.borderXLarge,
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s20,
            vertical: AppSpacing.s24,
          ),
          child: StatefulBuilder(
            builder: (modalContext, setModalState) {
              InputDecoration inputDeco(String label, String hint) {
                return InputDecoration(
                  filled: true,
                  fillColor: isDark ? colors.border : colors.background,
                  labelText: label,
                  hintText: hint,
                  labelStyle: AppTextStyles.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                  hintStyle: AppTextStyles.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: AppDecorations.borderLarge,
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: AppDecorations.borderLarge,
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: AppBorders.widthRegular,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                    vertical: AppSpacing.s14,
                  ),
                );
              }

              return Padding(
                padding: AppSpacing.all24,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '가고 싶은 곳 추가',
                            style: AppTextStyles.titleMedium.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => Navigator.pop(modalContext),
                            child: Container(
                              padding: EdgeInsets.all(AppSpacing.s6),
                              decoration: BoxDecoration(
                                color:
                                    isDark ? colors.border : colors.background,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.close,
                                size: 18,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Gaps.h20,

                      // 1. Google Places Search Area
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: searchController,
                              style: AppTextStyles.caption,
                              decoration: inputDeco(
                                '장소 검색 (구글맵 연동)',
                                '예: 오사카성, 야끼니꾸...',
                              ),
                            ),
                          ),
                          Gaps.w8,
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: AppDecorations.borderLarge,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.s16,
                                vertical: AppSpacing.s14,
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
                                        final result = await ref
                                            .read(tripRepositoryProvider)
                                            .searchGooglePlaces(searchQuery);

                                        result.when(
                                          success: (results) {
                                            setModalState(() {
                                              googleSearchResults = results;
                                            });
                                          },
                                          failure: (e) {
                                            throw e;
                                          },
                                        );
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
                      Gaps.h12,

                      // 2. Google Places Candidates
                      if (googleSearchResults.isNotEmpty &&
                          selectedGooglePlace == null) ...[
                        Container(
                          constraints: const BoxConstraints(maxHeight: 180),
                          decoration: BoxDecoration(
                            color: colors.background,
                            borderRadius: AppDecorations.borderLarge,
                            border: Border.all(color: colors.border),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: googleSearchResults.length,
                            separatorBuilder:
                                (context, idx) =>
                                    Divider(height: 1, color: colors.border),
                            itemBuilder: (context, idx) {
                              final item =
                                  googleSearchResults[idx]
                                      as Map<String, dynamic>;
                              final name = item['name'] ?? '';
                              final address = item['address'] ?? '';
                              final coverImage = item['coverImage'] ?? '';
                              final photoUrl = item['photoUrl'] as String?;
                              final photoHeaders =
                                  switch (item['_photoHeaders']) {
                                    final Map<String, String> headers =>
                                      headers,
                                    _ => null,
                                  };
                              final finalPhoto = photoUrl ?? coverImage;

                              return ListTile(
                                leading: ClipRRect(
                                  borderRadius: AppDecorations.borderSmall,
                                  child: AppNetworkImage(
                                    imageUrl: finalPhoto,
                                    httpHeaders: photoHeaders,
                                    width: 40,
                                    height: 40,
                                    fit: BoxFit.cover,
                                    errorWidget: Container(
                                      width: 40,
                                      height: 40,
                                      color: colors.border,
                                      child: Icon(
                                        Icons.place_outlined,
                                        size: 18,
                                        color: colors.textLight,
                                      ),
                                    ),
                                  ),
                                ),
                                title: Text(
                                  name,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  address,
                                  style: AppTextStyles.caption.copyWith(
                                    color: colors.textSecondary,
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
                        Gaps.h12,
                      ],

                      // 3. Selected Google Place Preview Card
                      if (selectedGooglePlace != null) ...[
                        Container(
                          padding: AppSpacing.all12,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.05),
                            border: Border.all(
                              color: AppColors.primary,
                              width: AppBorders.widthRegular,
                            ),
                            borderRadius: AppDecorations.borderLarge,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.check_circle_outline_rounded,
                                color: AppColors.primary,
                                size: 24,
                              ),
                              Gaps.w10,
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      selectedGooglePlace!['name'] ?? '',
                                      style: AppTextStyles.bodySmall.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Gaps.h2,
                                    Text(
                                      selectedGooglePlace!['address'] ?? '',
                                      style: AppTextStyles.caption.copyWith(
                                        color: colors.textSecondary,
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
                                child: Text(
                                  '변경',
                                  style: AppTextStyles.caption.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Gaps.h12,
                      ],

                      TextField(
                        controller: nameController,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: inputDeco('장소 이름 *', '장소 이름을 입력하세요.'),
                      ),
                      Gaps.h12,
                      TextField(
                        controller: addressController,
                        style: AppTextStyles.caption,
                        decoration: inputDeco('장소 주소 (선택)', '예: 오사카시 주오구...'),
                      ),
                      Gaps.h12,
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
                                      style: AppTextStyles.caption,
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
                      Gaps.h12,
                      TextField(
                        controller: memoController,
                        style: AppTextStyles.caption,
                        maxLines: 2,
                        decoration: inputDeco(
                          '장소 상세 메모 / 링크',
                          '메모나 관련 링크를 적어보세요...',
                        ),
                      ),
                      Gaps.h24,
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.buttonBackground,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 54),
                          shape: RoundedRectangleBorder(
                            borderRadius: AppDecorations.borderLarge,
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
                                (selectedGooglePlace!['lat'] as num).toDouble();
                            lng =
                                (selectedGooglePlace!['lng'] as num).toDouble();

                            final photoName =
                                selectedGooglePlace!['photoName'] as String?;
                            if (photoName != null && photoName.isNotEmpty) {
                              final coverUrl =
                                  Config.googlePlacesPhotoProxyPath(photoName);
                              finalMemo = '[coverImage: $coverUrl]\n$finalMemo';
                            } else {
                              final coverImage =
                                  selectedGooglePlace!['coverImage'] as String?;
                              if (coverImage != null && coverImage.isNotEmpty) {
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
                        child: Text(
                          '장소 등록 완료',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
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
    final tripId = widget.memo.workspace.trip.id;
    final userId = _currentUserId;
    if (userId == null) return;

    final result = await ref
        .read(currentUserTripWorkspaceProvider(tripId).notifier)
        .addWishlistPlace(
          name: name,
          address: address,
          category: category.name,
          memo: memo,
          lat: lat,
          lng: lng,
        );

    result.when(
      success: (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('가고 싶은 장소가 성공적으로 추가되었습니다.')),
          );
        }
      },
      failure: (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '장소 추가 실패: ${e.toString().replaceAll('Exception: ', '')}',
              ),
            ),
          );
        }
      },
    );
  }

  Widget _buildEmptyWishlist(bool isTotalEmpty) {
    final colors = AppColors.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.map_outlined, size: 64, color: colors.borderDark),
          Gaps.h12,
          Text(
            isTotalEmpty ? '가고 싶은 곳이 없습니다.' : '선택한 카테고리에 해당하는 장소가 없습니다.',
            style: AppTextStyles.bodyMedium.copyWith(
              color: colors.textSecondary,
            ),
          ),
          Gaps.h6,
          if (isTotalEmpty)
            Text(
              '상단 "+ 장소 추가" 버튼으로 가고 싶은 장소를 추가하고\n팀원들과 좋아요 투표를 진행해 보세요!',
              textAlign: TextAlign.center,
              style: AppTextStyles.caption.copyWith(color: colors.textLight),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final memo = widget.memo;
    final colors = AppColors.of(context);
    final allWishlistSchedules =
        memo.workspace.schedules.where((s) => s.status == 'wishlist').toList();

    var filteredSchedules = allWishlistSchedules;
    if (_selectedPlaceCategory != null) {
      filteredSchedules =
          allWishlistSchedules.where((schedule) {
            final linkedPlace = memo.placeFor(schedule.placeId);
            return linkedPlace?.category == _selectedPlaceCategory!.name;
          }).toList();
    }

    return Column(
      children: [
        if (!_isViewer)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s20,
              vertical: AppSpacing.s4,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '가고 싶은 곳 (${allWishlistSchedules.length}개)',
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.textSecondary,
                  ),
                ),
                TextButton.icon(
                  onPressed: showAddWishlistPlaceDialog,
                  icon: const Icon(
                    Icons.add_location_alt_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: Text(
                    '장소 추가',
                    style: AppTextStyles.caption.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s12,
                      vertical: AppSpacing.s6,
                    ),
                    backgroundColor: AppColors.primary.withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Gaps.h8,
        WishlistFilterChips(
          selectedCategory: _selectedPlaceCategory,
          onSelected: (cat) {
            setState(() {
              _selectedPlaceCategory = cat;
            });
          },
        ),
        Expanded(
          child:
              filteredSchedules.isEmpty
                  ? _buildEmptyWishlist(allWishlistSchedules.isEmpty)
                  : ListView.builder(
                    padding: AppSpacing.listTile,
                    itemCount: filteredSchedules.length,
                    itemBuilder: (context, index) {
                      final schedule = filteredSchedules[index];
                      return WishlistItemCard(
                        schedule: schedule,
                        memo: memo,
                        currentUserId: _currentUserId,
                        isViewer: _isViewer,
                        onVote: _voteOnWishlistPlace,
                        onDelete: _deleteWishlistPlace,
                        onTap:
                            () => context.pushScheduleDetail(
                              memo.workspace.trip.id,
                              schedule.id,
                            ),
                      );
                    },
                  ),
        ),
      ],
    );
  }
}

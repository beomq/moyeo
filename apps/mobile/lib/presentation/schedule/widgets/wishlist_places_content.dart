import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_borders.dart';
import '../../../../core/constants.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_filter_chips.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_item_card.dart';

class WishlistPlacesContent extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const WishlistPlacesContent({super.key, required this.workspace});

  @override
  ConsumerState<WishlistPlacesContent> createState() =>
      _WishlistPlacesContentState();
}

class _WishlistPlacesContentState extends ConsumerState<WishlistPlacesContent> {
  PlaceCategory? _selectedPlaceCategory;
  bool _requestedPhotoRefresh = false;

  String? get _currentUserId => ref.read(currentUserProvider)?.id;

  bool get _isViewer {
    return resolveTripMemberAccess(widget.workspace, _currentUserId).isViewer;
  }

  @override
  void initState() {
    super.initState();
    _ensurePhotosLoaded();
  }

  @override
  void didUpdateWidget(covariant WishlistPlacesContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace != widget.workspace) {
      _ensurePhotosLoaded();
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

  Future<void> _voteOnWishlistPlace(String scheduleId, bool vote) async {
    final userId = _currentUserId;
    if (userId == null) return;

    final result = await ref
        .read(tripScheduleViewModelProvider(widget.workspace.trip.id).notifier)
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
      final result = await ref
          .read(
            tripScheduleViewModelProvider(widget.workspace.trip.id).notifier,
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
        widget.workspace.trip.title.replaceAll(RegExp(r'\s*여행\s*$'), '').trim();

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      useRootNavigator: true,
      builder:
          (dialogContext) {
            final colors = AppColors.of(dialogContext);
            return Dialog(
              backgroundColor: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: AppDecorations.borderXLarge,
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
                              ? colors.border
                              : colors.background,
                      labelText: label,
                      hintText: hint,
                      labelStyle: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                      hintStyle: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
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
                              Text(
                                '가고싶은 장소 추가',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: colors.textPrimary,
                                ),
                              ),
                              GestureDetector(
                                onTap: () => Navigator.pop(modalContext),
                                child: Container(
                                  padding: EdgeInsets.all(AppSpacing.s6),
                                  decoration: BoxDecoration(
                                    color:
                                        isDark
                                            ? colors.border
                                            : const Color(0xFFF1F5F9),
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
                                style: const TextStyle(fontSize: 13),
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
                              border: Border.all(
                                color: colors.border,
                              ),
                            ),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: googleSearchResults.length,
                              separatorBuilder:
                                  (context, idx) => Divider(
                                    height: 1,
                                    color: colors.border,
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
                                        ? Config.googlePlacesPhotoUrl(photoName)
                                        : coverImage;

                                return ListTile(
                                  leading: ClipRRect(
                                    borderRadius: AppDecorations.borderSmall,
                                    child: CachedNetworkImage(
                                      imageUrl: finalPhoto,
                                      width: 40,
                                      height: 40,
                                      fit: BoxFit.cover,
                                      errorWidget:
                                          (context, url, err) => Container(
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
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: Text(
                                    address,
                                    style: TextStyle(
                                      fontSize: 11,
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        selectedGooglePlace!['name'] ?? '',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      Gaps.h2,
                                      Text(
                                        selectedGooglePlace!['address'] ?? '',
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
                          Gaps.h12,
                        ],

                        TextField(
                          controller: nameController,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: inputDeco('장소 이름 *', '장소 이름을 입력하세요.'),
                        ),
                        Gaps.h12,
                        TextField(
                          controller: addressController,
                          style: const TextStyle(fontSize: 13),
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
                        Gaps.h12,
                        TextField(
                          controller: memoController,
                          style: const TextStyle(fontSize: 13),
                          maxLines: 2,
                          decoration: inputDeco(
                            '장소 상세 메모 / 링크',
                            '메모나 관련 링크를 적어보세요...',
                          ),
                        ),
                        Gaps.h24,
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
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
                                  (selectedGooglePlace!['lat'] as num)
                                      .toDouble();
                              lng =
                                  (selectedGooglePlace!['lng'] as num)
                                      .toDouble();

                              final photoName =
                                  selectedGooglePlace!['photoName'] as String?;
                              if (photoName != null && photoName.isNotEmpty) {
                                final coverUrl =
                                    Config.googlePlacesPhotoProxyPath(
                                      photoName,
                                    );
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
    final tripId = widget.workspace.trip.id;
    final userId = _currentUserId;
    if (userId == null) return;

    final result = await ref
        .read(tripWorkspaceViewModelProvider(tripId).notifier)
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
            const SnackBar(content: Text('가고싶은 장소가 성공적으로 추가되었습니다.')),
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
            isTotalEmpty ? '가고싶은 장소가 없습니다.' : '선택한 카테고리에 해당하는 장소가 없습니다.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
            ),
          ),
          Gaps.h6,
          if (isTotalEmpty)
            Text(
              '상단 "+ 장소 추가" 버튼으로 가고싶은 장소를 추가하고\n팀원들과 좋아요 투표를 진행해 보세요!',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textLight, fontSize: 12),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final allWishlistSchedules =
        widget.workspace.schedules
            .where((s) => s.status == 'wishlist')
            .toList();

    var filteredSchedules = allWishlistSchedules;
    if (_selectedPlaceCategory != null) {
      filteredSchedules =
          allWishlistSchedules.where((schedule) {
            final linkedPlace =
                schedule.placeId != null
                    ? widget.workspace.places
                        .where((p) => p.id == schedule.placeId)
                        .firstOrNull
                    : null;
            return linkedPlace?.category == _selectedPlaceCategory!.name;
          }).toList();
    }

    return Column(
      children: [
        if (!_isViewer)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.s20,
              vertical: AppSpacing.s4,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '가고싶은 장소 (${allWishlistSchedules.length}개)',
                  style: TextStyle(
                    fontSize: 13,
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
                  label: const Text(
                    '장소 추가',
                    style: TextStyle(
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
                        workspace: widget.workspace,
                        currentUserId: _currentUserId,
                        isViewer: _isViewer,
                        onVote: _voteOnWishlistPlace,
                        onDelete: _deleteWishlistPlace,
                        onTap:
                            () => context.push(
                              '/trips/${widget.workspace.trip.id}/schedule/${schedule.id}',
                            ),
                      );
                    },
                  ),
        ),
      ],
    );
  }
}

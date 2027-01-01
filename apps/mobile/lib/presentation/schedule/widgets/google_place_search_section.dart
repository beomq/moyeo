import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/data/providers/trip_provider.dart';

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

class GooglePlaceSearchSection extends ConsumerStatefulWidget {
  final String tripTitle;
  final ValueChanged<GooglePlaceInfo?> onPlaceSelected;

  const GooglePlaceSearchSection({
    super.key,
    required this.tripTitle,
    required this.onPlaceSelected,
  });

  @override
  ConsumerState<GooglePlaceSearchSection> createState() =>
      _GooglePlaceSearchSectionState();
}

class _GooglePlaceSearchSectionState
    extends ConsumerState<GooglePlaceSearchSection> {
  final _googleSearchController = TextEditingController();
  List<dynamic> _searchResults = [];
  bool _isSearching = false;

  @override
  void dispose() {
    _googleSearchController.dispose();
    super.dispose();
  }

  InputDecoration _inputDeco(String hintText) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      filled: true,
      fillColor: isDark ? colors.border : colors.background,
      hintText: hintText,
      hintStyle: AppTextStyles.caption.copyWith(color: colors.textSecondary),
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

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: AppSpacing.all14,
      decoration: BoxDecoration(
        color: isDark ? colors.border : colors.surface,
        borderRadius: AppDecorations.borderLarge,
        border: Border.all(color: isDark ? colors.borderDark : colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '구글맵 장소 연동 (선택)',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.bold,
              color: colors.textSecondary,
            ),
          ),
          Gaps.h8,
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _googleSearchController,
                  decoration: _inputDeco('예: 야끼니꾸, 온천, 신사 등...'),
                  style: AppTextStyles.caption,
                ),
              ),
              Gaps.w8,
              ElevatedButton(
                onPressed:
                    _isSearching
                        ? null
                        : () async {
                          final query = _googleSearchController.text.trim();
                          if (query.isEmpty) return;

                          final prefix =
                              widget.tripTitle
                                  .replaceAll(RegExp(r'\s*여행\s*$'), '')
                                  .trim();

                          setState(() {
                            _isSearching = true;
                            _searchResults = [];
                          });

                          final searchQuery =
                              prefix.isNotEmpty && !query.startsWith(prefix)
                                  ? '$prefix $query'
                                  : query;

                          try {
                            final result = await ref
                                .read(tripRepositoryProvider)
                                .searchGooglePlaces(searchQuery);

                            result.when(
                              success: (results) {
                                if (!mounted) return;
                                setState(() {
                                  _searchResults = results;
                                });
                              },
                              failure: (e) {
                                throw e;
                              },
                            );
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    '장소를 검색하지 못했어요. 잠시 후 다시 시도해 주세요.',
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
                  backgroundColor: colors.buttonBackground,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s14,
                    vertical: AppSpacing.s12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: AppDecorations.borderMedium,
                  ),
                  elevation: 0,
                ),
                child:
                    _isSearching
                        ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                        : Text(
                          '검색',
                          style: AppTextStyles.caption.copyWith(
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
              ),
            ],
          ),
          if (_searchResults.isNotEmpty) ...[
            Gaps.h8,
            Container(
              constraints: const BoxConstraints(maxHeight: 150),
              decoration: BoxDecoration(
                color: isDark ? colors.border : colors.background,
                borderRadius: AppDecorations.borderMedium,
                border: Border.all(
                  color: isDark ? colors.borderDark : colors.border,
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: AppDecorations.borderMedium,
                clipBehavior: Clip.antiAlias,
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _searchResults.length,
                  separatorBuilder:
                      (context, index) => Divider(
                        height: 1,
                        color: isDark ? colors.borderDark : colors.border,
                      ),
                  itemBuilder: (context, index) {
                    final item = _searchResults[index];
                    final coverImage = item['coverImage'] ?? '';
                    final photoUrl = item['photoUrl'] as String?;
                    final photoHeaders = switch (item['_photoHeaders']) {
                      final Map<String, String> headers => headers,
                      _ => null,
                    };
                    final finalPhoto = photoUrl ?? coverImage;

                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s10,
                        vertical: AppSpacing.s2,
                      ),
                      leading: ClipRRect(
                        borderRadius: AppDecorations.borderSmall,
                        child: AppNetworkImage(
                          imageUrl: finalPhoto,
                          httpHeaders: photoHeaders,
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                          errorWidget: Container(
                            width: 36,
                            height: 36,
                            color: colors.border,
                            child: Icon(
                              Icons.place_outlined,
                              size: 16,
                              color: colors.textLight,
                            ),
                          ),
                        ),
                      ),
                      title: Text(
                        item['name'] ?? '',
                        style: AppTextStyles.caption.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        item['address'] ?? '',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        final place = GooglePlaceInfo(
                          name: item['name'] ?? '',
                          address: item['address'] ?? '',
                          lat: (item['lat'] as num).toDouble(),
                          lng: (item['lng'] as num).toDouble(),
                          category: item['category'] ?? 'etc',
                          photoName: item['photoName'] as String?,
                          coverImage: item['coverImage'] as String?,
                        );
                        widget.onPlaceSelected(place);
                        setState(() {
                          _googleSearchController.text = place.name;
                          _searchResults = [];
                        });
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

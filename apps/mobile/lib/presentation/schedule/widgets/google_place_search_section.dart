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
  /// 함께 보낼 수 있는 도시. 고른 것만 보내고, 고른 것은 늘 보인다.
  final List<String> cities;
  final ValueChanged<GooglePlaceInfo?> onPlaceSelected;

  const GooglePlaceSearchSection({
    super.key,
    required this.cities,
    required this.onPlaceSelected,
  });

  @override
  ConsumerState<GooglePlaceSearchSection> createState() =>
      GooglePlaceSearchSectionState();
}

class GooglePlaceSearchSectionState
    extends ConsumerState<GooglePlaceSearchSection> {
  final _googleSearchController = TextEditingController();
  List<dynamic> _searchResults = [];
  bool _isSearching = false;

  /// 함께 찾을 도시. 고르지 않았으면 첫 도시이고, 빼면 빈 글이다.
  String? _city;

  /// 마지막으로 찾았지만 결과가 없던 말.
  String? _notFound;
  String get _searchCity => _city ?? widget.cities.firstOrNull ?? '';

  @override
  void dispose() {
    _googleSearchController.dispose();
    super.dispose();
  }

  /// 몇 번째로 찾는 것인지. 나중에 누른 것의 답만 보여 준다.
  int _turn = 0;

  /// 다른 칸에 적은 [name]으로 바로 찾는다. 앞의 검색이 아직 돌고 있어도 된다.
  Future<void> searchFor(String name) {
    _googleSearchController.text = name;
    return _search();
  }

  Future<void> _search() async {
    final query = _googleSearchController.text.trim();
    if (query.isEmpty) return;
    final turn = ++_turn;
    bool latest() => mounted && turn == _turn;

    setState(() {
      _isSearching = true;
      _searchResults = [];
      _notFound = null;
    });

    final city = _searchCity;
    final searchQuery =
        city.isEmpty || query.contains(city) ? query : '$city $query';

    try {
      final result = await ref
          .read(tripRepositoryProvider)
          .searchGooglePlaces(searchQuery);

      result.when(
        success: (results) {
          if (!latest()) return;
          setState(() {
            _searchResults = results;
            _notFound = results.isEmpty ? searchQuery : null;
          });
        },
        failure: (e) {
          throw e;
        },
      );
    } catch (_) {
      if (mounted && latest()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('장소를 검색하지 못했어요. 잠시 후 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (latest()) {
        setState(() {
          _isSearching = false;
        });
      }
    }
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
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _isSearching ? null : _search(),
                  onChanged:
                      (_) =>
                          _notFound == null
                              ? null
                              : setState(() => _notFound = null),
                  style: AppTextStyles.caption,
                ),
              ),
              Gaps.w8,
              ElevatedButton(
                onPressed: _isSearching ? null : _search,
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
          if (widget.cities.isNotEmpty) ...[
            Gaps.h4,
            Wrap(
              spacing: AppSpacing.s8,
              children: [
                for (final city in widget.cities)
                  FilterChip(
                    label: Text('$city에서 찾기'),
                    labelStyle: AppTextStyles.caption.copyWith(
                      color:
                          city == _searchCity
                              ? context.primaryTint.text
                              : colors.textSecondary,
                    ),
                    selected: city == _searchCity,
                    showCheckmark: true,
                    checkmarkColor: context.primaryTint.text,
                    selectedColor: context.primaryTint.fill,
                    backgroundColor: Colors.transparent,
                    side: BorderSide(
                      color: isDark ? colors.borderDark : colors.border,
                    ),
                    onSelected: (on) => setState(() => _city = on ? city : ''),
                  ),
              ],
            ),
          ],
          if (_notFound case final asked?) ...[
            Gaps.h8,
            Semantics(
              liveRegion: true,
              child: Text(
                "'$asked' 검색 결과가 없어요. "
                '${asked == _googleSearchController.text.trim() ? '' : '도시를 빼거나 '}이름을 바꿔 다시 찾아 보세요.',
                style: AppTextStyles.caption.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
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

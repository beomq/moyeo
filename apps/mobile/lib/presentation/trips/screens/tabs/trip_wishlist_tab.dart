import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/trip_models.dart';
import '../../widgets/wishlist_places_content.dart';
import '../../widgets/wishlist_shopping_content.dart';

class TripWishlistTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripWishlistTab({super.key, required this.workspace});

  @override
  ConsumerState<TripWishlistTab> createState() => _TripWishlistTabState();
}

class _TripWishlistTabState extends ConsumerState<TripWishlistTab> {
  String _viewMode = 'places'; // 'places' or 'shopping'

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
                _buildSegmentButton('places', '가고싶은 장소'),
                _buildSegmentButton('shopping', '사고싶은 물건'),
              ],
            ),
          ),

          // 2. 바디 영역
          Expanded(
            child: _viewMode == 'places'
                ? WishlistPlacesContent(workspace: widget.workspace)
                : WishlistShoppingContent(workspace: widget.workspace),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentButton(String mode, String label) {
    final isSelected = _viewMode == mode;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() {
            _viewMode = mode;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: isSelected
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
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.w900 : FontWeight.bold,
              color: isSelected ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

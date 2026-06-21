import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';
import '../../../../core/util/currency_util.dart';

class ShoppingItemCard extends StatelessWidget {
  final ShoppingItem item;
  final VoidCallback onTap;
  final VoidCallback onPurchasedToggle;

  const ShoppingItemCard({
    super.key,
    required this.item,
    required this.onTap,
    required this.onPurchasedToggle,
  });

  IconData _getCategoryIcon(String cat) {
    switch (cat) {
      case 'food':
        return Icons.restaurant_outlined;
      case 'gift':
        return Icons.card_giftcard_outlined;
      case 'cosmetics':
        return Icons.face_retouching_natural_outlined;
      case 'souvenir':
        return Icons.shopping_bag_outlined;
      case 'etc':
      default:
        return Icons.more_horiz_outlined;
    }
  }

  Widget _buildCategoryIcon() {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: AppColors.primary.withAlpha(20),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        _getCategoryIcon(item.category),
        size: 24,
        color: AppColors.primary,
      ),
    );
  }

  Widget _buildPurchaseButton() {
    final isPurchased = item.isPurchased;
    return GestureDetector(
      onTap: onPurchasedToggle,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isPurchased ? Colors.grey.shade200 : AppColors.primary,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          isPurchased ? '구매취소' : '구매하기',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isPurchased ? AppColors.textSecondary : Colors.white,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rawImageUrl = item.imageUrl;
    final imageUrl =
        rawImageUrl != null && rawImageUrl.isNotEmpty
            ? toPublicStorageUrl(rawImageUrl)
            : null;

    return Card(
      elevation: 0,
      color: isDark ? const Color(0xFF161619) : Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: AppDecorations.borderMedium,
        side: BorderSide(
          color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 이미지 또는 카테고리 아이콘
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: imageUrl != null && imageUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: imageUrl,
                              width: 64,
                              height: 64,
                              fit: BoxFit.cover,
                              placeholder: (_, __) => Container(
                                width: 64,
                                height: 64,
                                color: Colors.grey.shade200,
                                child: const Icon(
                                  Icons.image,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              errorWidget: (_, __, ___) => _buildCategoryIcon(),
                            )
                          : _buildCategoryIcon(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: item.isPurchased
                                  ? AppColors.textLight
                                  : AppColors.textPrimary,
                              decoration: item.isPurchased
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          if (item.memo != null && item.memo!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              item.memo!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          const SizedBox(height: 6),
                          if (item.targetPrice != null)
                            Text(
                              '참고가 약 ${CurrencyUtil.formatAmount(item.targetPrice!, item.currency)}대',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          if (item.isPurchased && item.actualPrice != null)
                            Text(
                              '구매가: ${CurrencyUtil.formatAmount(item.actualPrice!, item.currency)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            _buildPurchaseButton(),
          ],
        ),
      ),
    );
  }
}

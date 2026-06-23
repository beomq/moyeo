import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_spacing.dart';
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

  Widget _buildCategoryIcon(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: colors.primary.withAlpha(20),
        borderRadius: AppDecorations.borderMedium,
      ),
      child: Icon(
        _getCategoryIcon(item.category),
        size: 24,
        color: colors.primary,
      ),
    );
  }

  Widget _buildPurchaseButton(BuildContext context) {
    final colors = AppColors.of(context);
    final isPurchased = item.isPurchased;
    return GestureDetector(
      onTap: onPurchasedToggle,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s10,
          vertical: AppSpacing.s6,
        ),
        decoration: BoxDecoration(
          color: isPurchased ? colors.catBackground : colors.primary,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          isPurchased ? '구매취소' : '구매하기',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isPurchased ? colors.textSecondary : Colors.white,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final rawImageUrl = item.imageUrl;
    final imageUrl =
        rawImageUrl != null && rawImageUrl.isNotEmpty
            ? toPublicStorageUrl(rawImageUrl)
            : null;

    return Card(
      elevation: 0,
      color: colors.surface,
      margin: const EdgeInsets.only(bottom: AppSpacing.s10),
      shape: RoundedRectangleBorder(
        borderRadius: AppDecorations.borderMedium,
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: AppSpacing.all12,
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
                      borderRadius: AppDecorations.borderMedium,
                      child:
                          imageUrl != null && imageUrl.isNotEmpty
                              ? CachedNetworkImage(
                                imageUrl: imageUrl,
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                                placeholder:
                                    (_, __) => Container(
                                      width: 64,
                                      height: 64,
                                      color: colors.catBackground,
                                      child: Icon(
                                        Icons.image,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                errorWidget:
                                    (_, __, ___) => _buildCategoryIcon(context),
                              )
                              : _buildCategoryIcon(context),
                    ),
                    Gaps.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.bold,
                              color:
                                  item.isPurchased
                                      ? colors.textLight
                                      : colors.textPrimary,
                              decoration:
                                  item.isPurchased
                                      ? TextDecoration.lineThrough
                                      : null,
                            ),
                          ),
                          if (item.memo != null && item.memo!.isNotEmpty) ...[
                            Gaps.h4,
                            Text(
                              item.memo!,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textSecondary,
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          Gaps.h6,
                          if (item.targetPrice != null)
                            Text(
                              '참고가 약 ${CurrencyUtil.formatAmount(item.targetPrice!, item.currency)}대',
                              style: AppTextStyles.caption.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          if (item.isPurchased && item.actualPrice != null)
                            Text(
                              '구매가: ${CurrencyUtil.formatAmount(item.actualPrice!, item.currency)}',
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colors.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Gaps.w12,
            _buildPurchaseButton(context),
          ],
        ),
      ),
    );
  }
}

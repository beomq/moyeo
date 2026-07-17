import 'package:flutter/material.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';

class ShoppingPurchaseDialog extends StatefulWidget {
  final ShoppingItem item;
  final void Function(double? actualPrice, bool addToExpense) onConfirm;

  const ShoppingPurchaseDialog({
    super.key,
    required this.item,
    required this.onConfirm,
  });

  @override
  State<ShoppingPurchaseDialog> createState() => _ShoppingPurchaseDialogState();
}

class _ShoppingPurchaseDialogState extends State<ShoppingPurchaseDialog> {
  late final TextEditingController _priceController;
  final ValueNotifier<bool> _addToExpense = ValueNotifier(true);

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController(
      text:
          widget.item.actualPrice != null
              ? widget.item.actualPrice!.toStringAsFixed(0)
              : (widget.item.targetPrice != null
                  ? widget.item.targetPrice!.toStringAsFixed(0)
                  : ''),
    );
  }

  @override
  void dispose() {
    _priceController.dispose();
    _addToExpense.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final media = MediaQuery.of(context);
    final metrics = AdaptiveLayout.of(context);
    final dialogInset = metrics.isCompact ? AppSpacing.s12 : AppSpacing.s24;

    return Dialog(
      insetPadding: EdgeInsets.fromLTRB(
        dialogInset,
        AppSpacing.s24,
        dialogInset,
        media.viewInsets.bottom + AppSpacing.s24,
      ),
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: AppDecorations.borderXLarge),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: metrics.isCompact ? double.infinity : 440,
          maxHeight:
              media.size.height - media.padding.vertical - (AppSpacing.s24 * 2),
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.all(
              metrics.isCompact ? AppSpacing.s16 : AppSpacing.s20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${widget.item.name} 구매 완료',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                Gaps.h16,
                TextField(
                  controller: _priceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor:
                        isDark ? colors.catBackground : colors.background,
                    labelText: '실제 구매 가격 (${widget.item.currency})',
                    labelStyle: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: AppDecorations.borderMedium,
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s14,
                      vertical: AppSpacing.s12,
                    ),
                  ),
                  style: const TextStyle(fontSize: 14),
                ),
                Gaps.h12,
                ValueListenableBuilder<bool>(
                  valueListenable: _addToExpense,
                  builder: (context, addToExpense, _) {
                    return Container(
                      padding: AppSpacing.all12,
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.06),
                        borderRadius: AppDecorations.borderMedium,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Checkbox(
                            key: const ValueKey('shopping-add-to-expense'),
                            value: addToExpense,
                            onChanged:
                                (value) => _addToExpense.value = value ?? true,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '개인 지출 (정산 제외)로 등록',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Gaps.h2,
                                Text(
                                  '작성자 소유의 나만 보기 경비로 생성됩니다.',
                                  style: AppTextStyles.caption.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                Gaps.h20,
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stackActions = constraints.maxWidth < 280;
                    final cancelButton = OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                        side: BorderSide(color: colors.border),
                        padding: AppSpacing.v14,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                      ),
                      child: const Text('취소'),
                    );
                    final confirmButton = ElevatedButton(
                      onPressed: () {
                        final price = double.tryParse(_priceController.text);
                        widget.onConfirm(price, _addToExpense.value);
                        Navigator.pop(context);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: Colors.white,
                        padding: AppSpacing.v14,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                        elevation: 0,
                      ),
                      child: const Text(
                        '확인',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    );

                    if (stackActions) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [cancelButton, Gaps.h10, confirmButton],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: cancelButton),
                        Gaps.w10,
                        Expanded(child: confirmButton),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

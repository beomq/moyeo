import 'package:flutter/material.dart';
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
  bool _addToExpense = true;

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController(
      text: widget.item.actualPrice != null
          ? widget.item.actualPrice!.toStringAsFixed(0)
          : (widget.item.targetPrice != null
              ? widget.item.targetPrice!.toStringAsFixed(0)
              : ''),
    );
  }

  @override
  void dispose() {
    _priceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return Dialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppDecorations.borderXLarge,
      ),
      child: Padding(
        padding: AppSpacing.all20,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.item.name} 구매 완료',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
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
            Container(
              padding: AppSpacing.all12,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.06),
                borderRadius: AppDecorations.borderMedium,
              ),
              child: Row(
                children: [
                  Checkbox(
                    value: _addToExpense,
                    onChanged: (value) {
                      setState(() {
                        _addToExpense = value ?? true;
                      });
                    },
                  ),
                  Expanded(
                    child: Text(
                      '이 구매를 개인 쇼핑 경비로 등록',
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Gaps.h20,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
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
                  ),
                ),
                Gaps.w10,
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      final price = double.tryParse(_priceController.text);
                      widget.onConfirm(price, _addToExpense);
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
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

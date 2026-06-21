import 'package:flutter/material.dart';
import '../../../../data/models/trip_models.dart';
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

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.item.name} 구매 완료',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _priceController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                labelText: '실제 구매 가격 (${widget.item.currency})',
                labelStyle: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              ),
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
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
                  const Expanded(
                    child: Text(
                      '이 구매를 개인 쇼핑 경비로 등록',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textSecondary,
                      side: BorderSide(color: Colors.grey.shade300),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('취소'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      final price = double.tryParse(_priceController.text);
                      widget.onConfirm(price, _addToExpense);
                      Navigator.pop(context);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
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

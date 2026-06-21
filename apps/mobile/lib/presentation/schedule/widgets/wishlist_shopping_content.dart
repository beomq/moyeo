import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/currency_util.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/shopping/viewmodels/shopping_list_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';

class WishlistShoppingContent extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const WishlistShoppingContent({super.key, required this.workspace});

  @override
  ConsumerState<WishlistShoppingContent> createState() => _WishlistShoppingContentState();
}

class _WishlistShoppingContentState extends ConsumerState<WishlistShoppingContent> {
  String _selectedShoppingCategory = '전체';
  final List<String> _shoppingCategories = [
    '전체',
    '주류',
    '화장품',
    '식품',
    '전자제품',
    '패션',
    '기타',
  ];

  String? get _currentUserId => ref.read(currentUserProvider)?.id;

  bool get _isViewer {
    return resolveTripMemberAccess(widget.workspace, _currentUserId).isViewer;
  }

  @override
  void initState() {
    super.initState();
    _initShoppingList();
  }

  @override
  void didUpdateWidget(covariant WishlistShoppingContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace.shoppingItems != widget.workspace.shoppingItems) {
      _initShoppingList();
    }
  }

  void _initShoppingList() {
    Future.microtask(() {
      ref
          .read(shoppingListViewModelProvider(widget.workspace.trip.id).notifier)
          .initialize(widget.workspace.shoppingItems);
    });
  }

  String _getShoppingCategoryName(String cat) {
    switch (cat) {
      case 'alcohol':
        return '주류';
      case 'electronics':
        return '전자제품';
      case 'fashion':
        return '패션';
      case 'food':
        return '식품';
      case 'cosmetics':
        return '화장품';
      case 'etc':
      default:
        return '기타';
    }
  }

  String _getShoppingCategoryKey(String catName) {
    switch (catName) {
      case '주류':
        return 'alcohol';
      case '전자제품':
        return 'electronics';
      case '패션':
        return 'fashion';
      case '식품':
        return 'food';
      case '화장품':
        return 'cosmetics';
      case '기타':
      default:
        return 'etc';
    }
  }

  void showAddShoppingItemDialog(BuildContext context) {
    final nameController = TextEditingController();
    final memoController = TextEditingController();
    final priceController = TextEditingController();
    String categoryName = '주류';
    String currency = widget.workspace.trip.baseCurrency;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) => Dialog(
        backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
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
                fillColor: isDark
                    ? const Color(0xFF1E1E24)
                    : const Color(0xFFF9FAFB),
                labelText: label,
                hintText: hint,
                labelStyle: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
                hintStyle: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.5,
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
                        const Text(
                          '새 쇼핑 물건 추가',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(modalContext),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: const BoxDecoration(
                              color: Color(0xFFF1F5F9),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 18,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: nameController,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: inputDeco(
                        '물건 이름 *',
                        '예: 사케, 돈키호테 과자 등...',
                      ),
                    ),
                    const SizedBox(height: 12),
                    CustomDropdownFormField<String>(
                      value: categoryName,
                      decoration: inputDeco('카테고리', ''),
                      items: _shoppingCategories
                          .where((c) => c != '전체')
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(c),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setModalState(() {
                            categoryName = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: priceController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: const TextStyle(fontSize: 13),
                            decoration: inputDeco('예산 가격', '예: 2000'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: CustomDropdownFormField<String>(
                            value: currency,
                            decoration: inputDeco('통화', ''),
                            items: const [
                              DropdownMenuItem(
                                value: 'JPY',
                                child: Text('JPY'),
                              ),
                              DropdownMenuItem(
                                value: 'KRW',
                                child: Text('KRW'),
                              ),
                              DropdownMenuItem(
                                value: 'USD',
                                child: Text('USD'),
                              ),
                              DropdownMenuItem(
                                value: 'EUR',
                                child: Text('EUR'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setModalState(() {
                                  currency = val;
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: memoController,
                      style: const TextStyle(fontSize: 13),
                      decoration: inputDeco('메모 (선택)', '상세 정보를 기재하세요.'),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 54),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () async {
                        final name = nameController.text.trim();
                        if (name.isEmpty) return;

                        final targetPrice = double.tryParse(priceController.text);
                        final category = _getShoppingCategoryKey(categoryName);
                        final memo = memoController.text.trim();

                        final result = await ref
                            .read(
                              shoppingListViewModelProvider(
                                widget.workspace.trip.id,
                              ).notifier,
                            )
                            .addItem(
                              name: name,
                              category: category,
                              targetPrice: targetPrice,
                              currency: currency,
                              memo: memo.isEmpty ? null : memo,
                            );

                        if (context.mounted) {
                          Navigator.pop(modalContext);
                          result.when(
                            success: (_) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('쇼핑 물건이 추가되었습니다.'),
                                ),
                              );
                            },
                            failure: (error) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('추가 실패: ${error.toString()}'),
                                ),
                              );
                            },
                          );
                        }
                      },
                      child: const Text(
                        '등록하기',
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
      ),
    );
  }

  void _showPurchaseCompleteSheet(BuildContext context, ShoppingItem item) {
    final priceController = TextEditingController(
      text: item.targetPrice != null ? item.targetPrice!.toStringAsFixed(0) : '',
    );
    final viewModel = ref.read(
      shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            24,
            20,
            MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '구매 완료',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${item.name} 실제 산 가격을 입력하면 기준가와 비교됩니다.',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: priceController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: '실제 구매가 (${item.currency})',
                  hintText: item.targetPrice != null
                      ? item.targetPrice!.toStringAsFixed(0)
                      : '9800',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        viewModel.completePurchase(item, null);
                        Navigator.pop(context);
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('가격 없이 완료'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        final price = double.tryParse(priceController.text);
                        viewModel.completePurchase(item, price);
                        Navigator.pop(context);
                      },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('구매 완료'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _showPriceEditDialog(BuildContext context, ShoppingItem item) {
    final priceController = TextEditingController(
      text: item.actualPrice != null ? item.actualPrice!.toStringAsFixed(0) : '',
    );

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('${item.name} 실제 구매가'),
          content: TextField(
            controller: priceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '구매 가격 (${item.currency})',
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(
                '취소',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () {
                final price = double.tryParse(priceController.text);
                if (price != null) {
                  ref
                      .read(
                        shoppingListViewModelProvider(
                          widget.workspace.trip.id,
                        ).notifier,
                      )
                      .updateActualPrice(item, price);
                }
                Navigator.pop(context);
              },
              child: const Text(
                '확인',
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildShoppingCard(ShoppingItem item) {
    final viewModel = ref.read(
      shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
    );
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final userBase = dashboardState.userBaseCurrency;
    final rates = dashboardState.rates;

    String priceLabel(double price, String currency) {
      final base = CurrencyUtil.formatAmount(price, currency);
      if (currency != userBase && rates != null) {
        final converted = CurrencyUtil.convertToBase(
          amount: price,
          fromCurrency: currency,
          base: userBase,
          rates: rates,
        );
        return '$base (≈ ${CurrencyUtil.formatAmount(converted, userBase)})';
      }
      return base;
    }

    return Dismissible(
      key: Key(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.red.shade400,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) {
        viewModel.deleteItem(item.id);
      },
      child: Card(
        elevation: 0,
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.grey.shade100),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              Checkbox(
                value: item.isPurchased,
                activeColor: AppColors.primary,
                onChanged: _isViewer
                    ? null
                    : (_) {
                        if (item.isPurchased) {
                          viewModel.togglePurchased(item);
                        } else {
                          _showPurchaseCompleteSheet(context, item);
                        }
                      },
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withAlpha(20),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _getShoppingCategoryName(item.category),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: item.isPurchased
                                  ? AppColors.textLight
                                  : AppColors.textPrimary,
                              decoration: item.isPurchased
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (item.memo != null && item.memo!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: Text(
                          item.memo!,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (item.targetPrice != null)
                    Text(
                      '예산: ${priceLabel(item.targetPrice!, item.currency)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  if (item.isPurchased) ...[
                    const SizedBox(height: 2),
                    GestureDetector(
                      onTap: _isViewer
                          ? null
                          : () => _showPriceEditDialog(context, item),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.secondary.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          item.actualPrice != null
                              ? '구매가: ${priceLabel(item.actualPrice!, item.currency)}'
                              : '가격 입력',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.secondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shoppingItems = ref.watch(
      shoppingListViewModelProvider(widget.workspace.trip.id),
    );

    final filteredItems = _selectedShoppingCategory == '전체'
        ? shoppingItems
        : shoppingItems
            .where(
              (item) =>
                  _getShoppingCategoryName(item.category) ==
                  _selectedShoppingCategory,
            )
            .toList();

    final pendingItems =
        filteredItems.where((item) => !item.isPurchased).toList();
    final purchasedItems =
        filteredItems.where((item) => item.isPurchased).toList();

    return Column(
      children: [
        if (!_isViewer)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '쇼핑 아이템 (${shoppingItems.length}개)',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textSecondary,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => showAddShoppingItemDialog(context),
                  icon: const Icon(
                    Icons.add_shopping_cart_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: const Text(
                    '물건 추가',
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
                    backgroundColor: AppColors.primary.withValues(
                      alpha: 0.08,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          const SizedBox(height: 8),
        Container(
          height: 50,
          color: Colors.white,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            itemCount: _shoppingCategories.length,
            itemBuilder: (context, index) {
              final cat = _shoppingCategories[index];
              final isSelected = cat == _selectedShoppingCategory;
              return GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedShoppingCategory = cat;
                  });
                },
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.primary : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? Colors.white : AppColors.textSecondary,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: filteredItems.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.shopping_cart_outlined,
                        size: 64,
                        color: Colors.grey.shade300,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '쇼핑 아이템이 없습니다.',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (pendingItems.isNotEmpty) ...[
                      _buildSectionHeader('사야 할 물건 (${pendingItems.length})'),
                      ...pendingItems.map((item) => _buildShoppingCard(item)),
                    ],
                    if (purchasedItems.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      _buildSectionHeader('구매 완료 (${purchasedItems.length})'),
                      ...purchasedItems.map((item) => _buildShoppingCard(item)),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

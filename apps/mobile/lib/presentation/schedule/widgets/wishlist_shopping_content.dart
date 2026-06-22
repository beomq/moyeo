import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_borders.dart';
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
  ConsumerState<WishlistShoppingContent> createState() =>
      _WishlistShoppingContentState();
}

class _WishlistShoppingContentState
    extends ConsumerState<WishlistShoppingContent> {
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
          .read(
            shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
          )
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
                                '새 쇼핑 물건 추가',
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
                        Gaps.h12,
                        CustomDropdownFormField<String>(
                          value: categoryName,
                          decoration: inputDeco('카테고리', ''),
                          items:
                              _shoppingCategories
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
                        Gaps.h12,
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: priceController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: const TextStyle(fontSize: 13),
                                decoration: inputDeco('예산 가격', '예: 2000'),
                              ),
                            ),
                            Gaps.w8,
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
                        Gaps.h12,
                        TextField(
                          controller: memoController,
                          style: const TextStyle(fontSize: 13),
                          decoration: inputDeco('메모 (선택)', '상세 정보를 기재하세요.'),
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

                            final targetPrice = double.tryParse(
                              priceController.text,
                            );
                            final category = _getShoppingCategoryKey(
                              categoryName,
                            );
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
                                      content: Text(
                                        '추가 실패: ${error.toString()}',
                                      ),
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
          );
        },
    );
  }

  void _showPurchaseCompleteSheet(BuildContext context, ShoppingItem item) {
    final priceController = TextEditingController(
      text:
          item.targetPrice != null ? item.targetPrice!.toStringAsFixed(0) : '',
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
            AppSpacing.s20,
            AppSpacing.s24,
            AppSpacing.s20,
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
              Gaps.h6,
              Text(
                '${item.name} 실제 산 가격을 입력하면 기준가와 비교됩니다.',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              Gaps.h16,
              TextField(
                controller: priceController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: '실제 구매가 (${item.currency})',
                  hintText:
                      item.targetPrice != null
                          ? item.targetPrice!.toStringAsFixed(0)
                          : '9800',
                  border: const OutlineInputBorder(),
                ),
              ),
              Gaps.h16,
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
                          borderRadius: AppDecorations.borderMedium,
                        ),
                      ),
                      child: const Text('가격 없이 완료'),
                    ),
                  ),
                  Gaps.w10,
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
                          borderRadius: AppDecorations.borderMedium,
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
      text:
          item.actualPrice != null ? item.actualPrice!.toStringAsFixed(0) : '',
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
      padding: EdgeInsets.only(left: AppSpacing.s4, bottom: AppSpacing.s8),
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
        padding: EdgeInsets.symmetric(horizontal: AppSpacing.s20),
        decoration: BoxDecoration(
          color: Colors.red.shade400,
          borderRadius: AppDecorations.borderMedium,
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) {
        viewModel.deleteItem(item.id);
      },
      child: Card(
        elevation: 0,
        color: Colors.white,
        margin: EdgeInsets.only(bottom: AppSpacing.s8),
        shape: RoundedRectangleBorder(
          borderRadius: AppDecorations.borderMedium,
          side: BorderSide(color: Colors.grey.shade100),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.s8,
            vertical: AppSpacing.s12,
          ),
          child: Row(
            children: [
              Checkbox(
                value: item.isPurchased,
                activeColor: AppColors.primary,
                onChanged:
                    _isViewer
                        ? null
                        : (_) {
                          if (item.isPurchased) {
                            viewModel.togglePurchased(item);
                          } else {
                            _showPurchaseCompleteSheet(context, item);
                          }
                        },
              ),
              Gaps.w4,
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
                        Gaps.w8,
                        Expanded(
                          child: Text(
                            item.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color:
                                  item.isPurchased
                                      ? AppColors.textLight
                                      : AppColors.textPrimary,
                              decoration:
                                  item.isPurchased
                                      ? TextDecoration.lineThrough
                                      : null,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (item.memo != null && item.memo!.isNotEmpty) ...[
                      Gaps.h4,
                      Padding(
                        padding: EdgeInsets.only(left: AppSpacing.s2),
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
              Gaps.w12,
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
                    Gaps.h2,
                    GestureDetector(
                      onTap:
                          _isViewer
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
              Gaps.w8,
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shoppingItems = ref.watch(
      shoppingListViewModelProvider(widget.workspace.trip.id),
    );

    final filteredItems =
        _selectedShoppingCategory == '전체'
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
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.s20,
              vertical: AppSpacing.s4,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '쇼핑 아이템 (${shoppingItems.length}개)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: colors.textSecondary,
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
        Container(
          height: 50,
          color: colors.surface,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: AppSpacing.listTile,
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
                  margin: EdgeInsets.only(right: AppSpacing.s8),
                  padding: EdgeInsets.symmetric(horizontal: AppSpacing.s12),
                  decoration: BoxDecoration(
                    color:
                        isSelected ? AppColors.primary : colors.catBackground,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                      color:
                          isSelected ? Colors.white : colors.textSecondary,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child:
              filteredItems.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.shopping_cart_outlined,
                            size: 64,
                            color: colors.borderDark,
                          ),
                          Gaps.h12,
                          Text(
                            '쇼핑 아이템이 없습니다.',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView(
                    padding: AppSpacing.all16,
                    children: [
                      if (pendingItems.isNotEmpty) ...[
                        _buildSectionHeader('사야 할 물건 (${pendingItems.length})'),
                        ...pendingItems.map((item) => _buildShoppingCard(item)),
                      ],
                      if (purchasedItems.isNotEmpty) ...[
                        Gaps.h24,
                        _buildSectionHeader('구매 완료 (${purchasedItems.length})'),
                        ...purchasedItems.map(
                          (item) => _buildShoppingCard(item),
                        ),
                      ],
                    ],
                  ),
        ),
      ],
    );
  }
}

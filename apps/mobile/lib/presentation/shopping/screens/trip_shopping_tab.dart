import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/shopping/viewmodels/shopping_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

// 새롭게 분리한 위젯 임포트
import 'package:moyeo/presentation/shopping/widgets/shopping_item_card.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_detail_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_form_dialog.dart';

class TripShoppingTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripShoppingTab({super.key, required this.workspace});

  @override
  ConsumerState<TripShoppingTab> createState() => _TripShoppingTabState();
}

class _TripShoppingTabState extends ConsumerState<TripShoppingTab> {
  String _selectedCategory = '전체';
  final List<String> _categories = ['전체', '음식', '선물', '화장품', '기념품', '기타'];

  String? get _currentUserId => ref.read(currentUserProvider)?.id;

  @override
  void initState() {
    super.initState();
    _initShoppingList();
  }

  @override
  void didUpdateWidget(covariant TripShoppingTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace.shoppingItems != widget.workspace.shoppingItems) {
      _initShoppingList();
    }
  }

  void _initShoppingList() {
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(
            shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(widget.workspace.shoppingItems);
    });
  }

  void _selectCategory(String category) {
    if (_selectedCategory == category) return;
    setState(() {
      _selectedCategory = category;
    });
  }

  String _getCategoryName(String cat) {
    switch (cat.toLowerCase().trim()) {
      case 'food':
      case '음식':
        return '음식';
      case 'gift':
      case '선물':
        return '선물';
      case 'cosmetics':
      case '화장품':
        return '화장품';
      case 'souvenir':
      case '기념품':
        return '기념품';
      case 'etc':
      case '기타':
        return '기타';
      default:
        return cat.isNotEmpty ? cat : '기타';
    }
  }

  void _showAddDialog(BuildContext context, {ShoppingItem? item}) {
    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        return ShoppingFormDialog(
          item: item,
          tripBaseCurrency: widget.workspace.trip.baseCurrency,
          categories: _categories,
          onSave: (name, categoryKey, targetPrice, currency, memo, imageFile) {
            final viewModel = ref.read(
              shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
            );
            if (item != null) {
              viewModel.updateItem(
                item: item,
                name: name,
                category: categoryKey,
                targetPrice: targetPrice,
                currency: currency,
                memo: memo.isEmpty ? null : memo,
                imageFile: imageFile,
              );
            } else {
              viewModel.addItem(
                name: name,
                category: categoryKey,
                targetPrice: targetPrice,
                currency: currency,
                memo: memo.isEmpty ? null : memo,
                imageFile: imageFile,
              );
            }
          },
        );
      },
    );
  }

  void _showPurchaseCompleteDialog(BuildContext context, ShoppingItem item) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return ShoppingPurchaseDialog(
          item: item,
          onConfirm: (actualPrice, addToExpense) {
            final viewModel = ref.read(
              shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
            );
            viewModel.completePurchase(item, actualPrice);

            if (addToExpense && actualPrice != null && actualPrice > 0) {
              final paidBy =
                  ref
                      .read(
                        tripWorkspaceViewModelProvider(
                          widget.workspace.trip.id,
                        ),
                      )
                      .whenOrNull(
                        success:
                            (w) =>
                                w.members
                                    .firstWhere(
                                      (m) => m.id == _currentUserId,
                                      orElse: () => w.members.first,
                                    )
                                    .id,
                      ) ??
                  '';
              viewModel.convertToExpense(
                item: item.copyWith(actualPrice: actualPrice),
                paidBy: paidBy,
              );
            }
          },
        );
      },
    );
  }

  void _showDetailDialog(BuildContext context, ShoppingItem item) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return ShoppingDetailDialog(
          item: item,
          onEdit: () {
            Navigator.pop(dialogContext);
            _showAddDialog(context, item: item);
          },
          onDelete: () {
            ref
                .read(
                  shoppingListViewModelProvider(
                    widget.workspace.trip.id,
                  ).notifier,
                )
                .deleteItem(item.id);
            Navigator.pop(dialogContext);
          },
        );
      },
    );
  }

  void _onPurchasedToggle(ShoppingItem item) {
    if (item.isPurchased) {
      ref
          .read(
            shoppingListViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .togglePurchased(item);
      return;
    }
    _showPurchaseCompleteDialog(context, item);
  }

  Widget _buildSectionHeader(String title, AppColorsExtension colors) {
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.s4,
        bottom: AppSpacing.s8,
      ),
      child: Text(
        title,
        style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tripId = widget.workspace.trip.id;
    final shoppingItems = ref.watch(shoppingListViewModelProvider(tripId));
    final colors = AppColors.of(context);

    // 카테고리 필터링 적용
    final filteredItems =
        _selectedCategory == '전체'
            ? shoppingItems
            : shoppingItems
                .where(
                  (item) =>
                      _getCategoryName(item.category) == _selectedCategory,
                )
                .toList();

    // 구매 완료와 미완료 분류
    final pendingItems =
        filteredItems.where((item) => !item.isPurchased).toList();
    final purchasedItems =
        filteredItems.where((item) => item.isPurchased).toList();

    return Material(
      color: colors.background,
      child: Stack(
        children: [
          Column(
            children: [
              // 카테고리 필터 바
              Container(
                height: 50,
                color: colors.surface,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: AppSpacing.listTile,
                  itemCount: _categories.length,
                  itemBuilder: (context, index) {
                    final cat = _categories[index];
                    final isSelected = cat == _selectedCategory;
                    return GestureDetector(
                      onTap: () => _selectCategory(cat),
                      child: Container(
                        margin: const EdgeInsets.only(right: AppSpacing.s8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s12,
                        ),
                        decoration: BoxDecoration(
                          color:
                              isSelected
                                  ? colors.primary
                                  : colors.catBackground,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          cat,
                          style: AppTextStyles.caption.copyWith(
                            fontWeight:
                                isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                            color:
                                isSelected
                                    ? Colors.white
                                    : colors.textSecondary,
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
                              Gaps.h16,
                              Text(
                                '쇼핑 목록이 비어있습니다.',
                                style: AppTextStyles.bodySmall,
                              ),
                            ],
                          ),
                        )
                        : SingleChildScrollView(
                          key: PageStorageKey(
                            'shopping_list_${widget.workspace.trip.id}_$_selectedCategory',
                          ),
                          primary: true,
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.s16,
                            AppSpacing.s16,
                            AppSpacing.s16,
                            96,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (pendingItems.isNotEmpty) ...[
                                _buildSectionHeader(
                                  '살 것 (${pendingItems.length})',
                                  colors,
                                ),
                                ...pendingItems.map(
                                  (item) => ShoppingItemCard(
                                    item: item,
                                    onTap:
                                        () => _showDetailDialog(context, item),
                                    onPurchasedToggle:
                                        () => _onPurchasedToggle(item),
                                  ),
                                ),
                              ],
                              if (purchasedItems.isNotEmpty) ...[
                                Gaps.h24,
                                _buildSectionHeader(
                                  '구매 완료 (${purchasedItems.length})',
                                  colors,
                                ),
                                ...purchasedItems.map(
                                  (item) => ShoppingItemCard(
                                    item: item,
                                    onTap:
                                        () => _showDetailDialog(context, item),
                                    onPurchasedToggle:
                                        () => _onPurchasedToggle(item),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
              ),
            ],
          ),
          Positioned(
            right: AppSpacing.s16,
            bottom: AppSpacing.s16,
            child: FloatingActionButton(
              onPressed: () => _showAddDialog(context),
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: AppDecorations.borderLarge,
              ),
              child: const Icon(Icons.add),
            ),
          ),
        ],
      ),
    );
  }
}

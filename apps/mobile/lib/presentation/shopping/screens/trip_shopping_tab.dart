import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';
import '../../../../core/util/currency_util.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/shopping/viewmodels/shopping_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';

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
    switch (cat) {
      case 'food':
        return '음식';
      case 'gift':
        return '선물';
      case 'cosmetics':
        return '화장품';
      case 'souvenir':
        return '기념품';
      case 'etc':
      default:
        return '기타';
    }
  }

  String _getCategoryKey(String catName) {
    switch (catName) {
      case '음식':
        return 'food';
      case '선물':
        return 'gift';
      case '화장품':
        return 'cosmetics';
      case '기념품':
        return 'souvenir';
      case '기타':
      default:
        return 'etc';
    }
  }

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

  @override
  Widget build(BuildContext context) {
    final tripId = widget.workspace.trip.id;
    final shoppingItems = ref.watch(shoppingListViewModelProvider(tripId));
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
                color: isDark ? const Color(0xFF161619) : Colors.white,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: _categories.length,
                  itemBuilder: (context, index) {
                    final cat = _categories[index];
                    final isSelected = cat == _selectedCategory;
                    return GestureDetector(
                      onTap: () => _selectCategory(cat),
                      child: Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color:
                              isSelected
                                  ? colors.primary
                                  : (isDark
                                      ? const Color(0xFF1E1E24)
                                      : Colors.grey.shade100),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          cat,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                isSelected ? FontWeight.bold : FontWeight.normal,
                            color: isSelected ? Colors.white : colors.textSecondary,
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
                                color:
                                    isDark
                                        ? const Color(0xFF2E2E38)
                                        : Colors.grey.shade300,
                              ),
                              const SizedBox(height: 12),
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
                        : SingleChildScrollView(
                          key: PageStorageKey('shopping_list_${widget.workspace.trip.id}_$_selectedCategory'),
                          primary: true,
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (pendingItems.isNotEmpty) ...[
                                _buildSectionHeader(
                                  '사야 할 물건 (${pendingItems.length})',
                                ),
                                ...pendingItems.map(_buildShoppingCard),
                              ],
                              if (purchasedItems.isNotEmpty) ...[
                                    const SizedBox(height: 24),
                                    _buildSectionHeader(
                                      '구매 완료 (${purchasedItems.length})',
                                    ),
                                    ...purchasedItems.map(_buildShoppingCard),
                              ],
                            ],
                          ),
                        ),
              ),
            ],
          ),
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton(
              onPressed: () => _showAddDialog(context),
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: const Icon(Icons.add),
            ),
          ),
        ],
      ),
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
                onTap: () => _showDetailDialog(context, item),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 이미지 또는 카테고리 아이콘
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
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
                                      color: Colors.grey.shade200,
                                      child: const Icon(
                                        Icons.image,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                errorWidget:
                                    (_, __, ___) => _buildCategoryIcon(item),
                              )
                              : _buildCategoryIcon(item),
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
                              color:
                                  item.isPurchased
                                      ? AppColors.textLight
                                      : AppColors.textPrimary,
                              decoration:
                                  item.isPurchased
                                      ? TextDecoration.lineThrough
                                      : null,
                            ),
                          ),
                          if (item.memo != null && item.memo!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              item.memo!,
                              style: TextStyle(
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
                              style: TextStyle(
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
            _buildPurchaseButton(item),
          ],
        ),
      ),
    );
  }

  Widget _buildPurchaseButton(ShoppingItem item) {
    final isPurchased = item.isPurchased;

    return GestureDetector(
      onTap: () => _onPurchasedToggle(item),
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

  Widget _buildCategoryIcon(ShoppingItem item) {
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

  void _showAddDialog(BuildContext context, {ShoppingItem? item}) {
    final isEdit = item != null;
    final nameController = TextEditingController(text: item?.name ?? '');
    final memoController = TextEditingController(text: item?.memo ?? '');
    final priceController = TextEditingController(
      text:
          item?.targetPrice != null
              ? item!.targetPrice!.toStringAsFixed(0)
              : '',
    );
    String categoryName = _getCategoryName(item?.category ?? 'etc');
    String currency = item?.currency ?? widget.workspace.trip.baseCurrency;
    File? selectedImage;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            InputDecoration inputDeco(String label) {
              return InputDecoration(
                filled: true,
                fillColor:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                labelText: label,
                labelStyle: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.5,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              );
            }

            Future<void> pickImage(ImageSource source) async {
              final picked = await ImagePicker().pickImage(source: source);
              if (!dialogContext.mounted) return;
              if (picked != null) {
                setModalState(() {
                  selectedImage = File(picked.path);
                });
              }
            }

            Widget buildImagePreview() {
              final imageUrl =
                  item?.imageUrl != null && item!.imageUrl!.isNotEmpty
                      ? toPublicStorageUrl(item.imageUrl)
                      : null;

              if (selectedImage != null) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.file(
                    selectedImage!,
                    height: 160,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                );
              }
              if (imageUrl != null && imageUrl.isNotEmpty) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: CachedNetworkImage(
                    imageUrl: imageUrl,
                    height: 160,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    placeholder:
                        (_, __) => Container(
                          height: 160,
                          color: Colors.grey.shade200,
                          child: const Icon(Icons.image),
                        ),
                    errorWidget: (_, __, ___) => _buildImagePlaceholder(),
                  ),
                );
              }
              return _buildImagePlaceholder();
            }

            return Dialog(
              backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isEdit ? '쇼핑 아이템 수정' : '새 쇼핑 아이템 추가',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => Navigator.pop(dialogContext),
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF1F5F9),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close,
                                size: 16,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // 이미지 선택
                      buildImagePreview(),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => pickImage(ImageSource.camera),
                              icon: const Icon(
                                Icons.camera_alt_outlined,
                                size: 18,
                              ),
                              label: const Text(
                                '촬영',
                                style: TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
                                side: BorderSide(color: Colors.grey.shade300),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => pickImage(ImageSource.gallery),
                              icon: const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                              label: const Text(
                                '갤러리',
                                style: TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
                                side: BorderSide(color: Colors.grey.shade300),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      TextField(
                        controller: nameController,
                        decoration: inputDeco('물건 이름 *'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      CustomDropdownFormField<String>(
                        value: categoryName,
                        decoration: inputDeco('카테고리'),
                        items:
                            _categories
                                .where((c) => c != '전체')
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(
                                      c,
                                      style: const TextStyle(fontSize: 13),
                                    ),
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
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: inputDeco('예상 가격 (선택)'),
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: CustomDropdownFormField<String>(
                              value: currency,
                              decoration: inputDeco('통화'),
                              items: const [
                                DropdownMenuItem(
                                  value: 'JPY',
                                  child: Text(
                                    'JPY',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'KRW',
                                  child: Text(
                                    'KRW',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'USD',
                                  child: Text(
                                    'USD',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'EUR',
                                  child: Text(
                                    'EUR',
                                    style: TextStyle(fontSize: 12),
                                  ),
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
                        decoration: inputDeco('메모 (선택)'),
                        maxLines: 2,
                        style: const TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () {
                          final name = nameController.text.trim();
                          if (name.isEmpty) return;

                          final targetPrice = double.tryParse(
                            priceController.text,
                          );
                          final category = _getCategoryKey(categoryName);
                          final memo = memoController.text.trim();

                          final viewModel = ref.read(
                            shoppingListViewModelProvider(
                              widget.workspace.trip.id,
                            ).notifier,
                          );

                          if (isEdit) {
                            viewModel.updateItem(
                              item: item,
                              name: name,
                              category: category,
                              targetPrice: targetPrice,
                              currency: currency,
                              memo: memo.isEmpty ? null : memo,
                              imageFile: selectedImage,
                            );
                          } else {
                            viewModel.addItem(
                              name: name,
                              category: category,
                              targetPrice: targetPrice,
                              currency: currency,
                              memo: memo.isEmpty ? null : memo,
                              imageFile: selectedImage,
                            );
                          }
                          Navigator.pop(dialogContext);
                        },
                        child: Text(
                          isEdit ? '수정하기' : '등록하기',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildImagePlaceholder({double height = 160}) {
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image_outlined, size: 40, color: Colors.grey.shade400),
          const SizedBox(height: 8),
          Text(
            '이미지를 등록해보세요 (선택)',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
          ),
        ],
      ),
    );
  }

  void _showPurchaseCompleteDialog(BuildContext context, ShoppingItem item) {
    final priceController = TextEditingController(
      text:
          item.actualPrice != null
              ? item.actualPrice!.toStringAsFixed(0)
              : (item.targetPrice != null
                  ? item.targetPrice!.toStringAsFixed(0)
                  : ''),
    );
    bool addToExpense = true;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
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
                      '${item.name} 구매 완료',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: priceController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor:
                            isDark
                                ? const Color(0xFF1E1E24)
                                : const Color(0xFFF9FAFB),
                        labelText: '실제 구매 가격 (${item.currency})',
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
                            value: addToExpense,
                            onChanged: (value) {
                              setModalState(() {
                                addToExpense = value ?? true;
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
                            onPressed: () => Navigator.pop(dialogContext),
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
                              final price = double.tryParse(
                                priceController.text,
                              );
                              final viewModel = ref.read(
                                shoppingListViewModelProvider(
                                  widget.workspace.trip.id,
                                ).notifier,
                              );

                              viewModel.completePurchase(item, price);

                              if (addToExpense && price != null && price > 0) {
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
                                                        (m) =>
                                                            m.id ==
                                                            _currentUserId,
                                                        orElse:
                                                            () =>
                                                                w.members.first,
                                                      )
                                                      .id,
                                        ) ??
                                    '';
                                viewModel.convertToExpense(
                                  item: item.copyWith(actualPrice: price),
                                  paidBy: paidBy,
                                );
                              }

                              Navigator.pop(dialogContext);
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
          },
        );
      },
    );
  }

  void _showDetailDialog(BuildContext context, ShoppingItem item) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final imageUrl =
        item.imageUrl != null && item.imageUrl!.isNotEmpty
            ? toPublicStorageUrl(item.imageUrl)
            : null;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '쇼핑 아이템 상세',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => Navigator.pop(dialogContext),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Color(0xFFF1F5F9),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child:
                        imageUrl != null && imageUrl.isNotEmpty
                            ? CachedNetworkImage(
                              imageUrl: imageUrl,
                              height: 220,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              placeholder:
                                  (_, __) => Container(
                                    height: 220,
                                    color: Colors.grey.shade200,
                                    child: const Icon(Icons.image),
                                  ),
                              errorWidget:
                                  (_, __, ___) =>
                                      _buildImagePlaceholder(height: 220),
                            )
                            : _buildImagePlaceholder(height: 220),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    item.name,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (item.memo != null && item.memo!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      item.memo!,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Icon(
                        _getCategoryIcon(item.category),
                        size: 18,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _getCategoryName(item.category),
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (item.targetPrice != null)
                    Text(
                      '예상 가격: ${CurrencyUtil.formatAmount(item.targetPrice!, item.currency)}',
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  if (item.isPurchased && item.actualPrice != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      '실제 구매가: ${CurrencyUtil.formatAmount(item.actualPrice!, item.currency)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            _showAddDialog(context, item: item);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: const BorderSide(color: AppColors.primary),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            '수정',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => Navigator.pop(dialogContext),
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
                            '닫기',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () {
                        ref
                            .read(
                              shoppingListViewModelProvider(
                                widget.workspace.trip.id,
                              ).notifier,
                            )
                            .deleteItem(item.id);
                        Navigator.pop(dialogContext);
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: const BorderSide(color: Colors.red),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('삭제'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

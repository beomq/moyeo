import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_borders.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';
import '../../common_widgets/custom_dropdown.dart';

class ShoppingFormDialog extends StatefulWidget {
  final ShoppingItem? item;
  final String tripBaseCurrency;
  final List<String> categories;
  final void Function(
    String name,
    String categoryKey,
    double? targetPrice,
    String currency,
    String memo,
    File? imageFile,
  ) onSave;

  const ShoppingFormDialog({
    super.key,
    this.item,
    required this.tripBaseCurrency,
    required this.categories,
    required this.onSave,
  });

  @override
  State<ShoppingFormDialog> createState() => _ShoppingFormDialogState();
}

class _ShoppingFormDialogState extends State<ShoppingFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _memoController;
  late final TextEditingController _priceController;

  late String _categoryName;
  late String _currency;
  File? _selectedImage;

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

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.item?.name ?? '');
    _memoController = TextEditingController(text: widget.item?.memo ?? '');
    _priceController = TextEditingController(
      text: widget.item?.targetPrice != null
          ? widget.item!.targetPrice!.toStringAsFixed(0)
          : '',
    );
    _categoryName = _getCategoryName(widget.item?.category ?? 'etc');
    _currency = widget.item?.currency ?? widget.tripBaseCurrency;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _memoController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source);
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        _selectedImage = File(picked.path);
      });
    }
  }

  Widget _buildImagePlaceholder(BuildContext context, {double height = 160}) {
    final colors = AppColors.of(context);
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.catBackground,
        borderRadius: AppDecorations.borderLarge,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image_outlined, size: 40, color: colors.textLight),
          Gaps.h8,
          Text(
            '이미지를 등록해보세요 (선택)',
            style: TextStyle(fontSize: 12, color: colors.textLight),
          ),
        ],
      ),
    );
  }

  Widget _buildImagePreview(BuildContext context) {
    final colors = AppColors.of(context);
    final imageUrl = widget.item?.imageUrl != null && widget.item!.imageUrl!.isNotEmpty
        ? toPublicStorageUrl(widget.item!.imageUrl)
        : null;

    if (_selectedImage != null) {
      return ClipRRect(
        borderRadius: AppDecorations.borderLarge,
        child: Image.file(
          _selectedImage!,
          height: 160,
          width: double.infinity,
          fit: BoxFit.cover,
        ),
      );
    }
    if (imageUrl != null && imageUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: AppDecorations.borderLarge,
        child: CachedNetworkImage(
          imageUrl: imageUrl,
          height: 160,
          width: double.infinity,
          fit: BoxFit.cover,
          placeholder: (_, __) => Container(
            height: 160,
            color: colors.catBackground,
            child: Icon(Icons.image, color: colors.textSecondary),
          ),
          errorWidget: (_, __, ___) => _buildImagePlaceholder(context),
        ),
      );
    }
    return _buildImagePlaceholder(context);
  }

  InputDecoration _inputDeco(String label, BuildContext context, AppColorsExtension colors, bool isDark) {
    return InputDecoration(
      filled: true,
      fillColor: isDark ? colors.catBackground : colors.background,
      labelText: label,
      labelStyle: TextStyle(
        color: colors.textSecondary,
        fontSize: 13,
      ),
      border: OutlineInputBorder(
        borderRadius: AppDecorations.borderMedium,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: AppDecorations.borderMedium,
        borderSide: BorderSide(
          color: colors.primary,
          width: AppBorders.widthRegular,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s14,
        vertical: AppSpacing.s12,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final isEdit = widget.item != null;

    return Dialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppDecorations.borderXLarge,
      ),
      child: SingleChildScrollView(
        child: Padding(
          padding: AppSpacing.all20,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isEdit ? '쇼핑 아이템 수정' : '새 쇼핑 아이템 추가',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: colors.textPrimary,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.s4),
                      decoration: BoxDecoration(
                        color: colors.catBackground,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close,
                        size: 16,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              Gaps.h20,

              // 이미지 선택
              _buildImagePreview(context),
              Gaps.h10,
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickImage(ImageSource.camera),
                      icon: const Icon(
                        Icons.camera_alt_outlined,
                        size: 18,
                      ),
                      label: const Text(
                        '촬영',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                        side: BorderSide(color: colors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  Gaps.w8,
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickImage(ImageSource.gallery),
                      icon: const Icon(
                        Icons.photo_library_outlined,
                        size: 18,
                      ),
                      label: const Text(
                        '갤러리',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                        side: BorderSide(color: colors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Gaps.h16,

              TextField(
                controller: _nameController,
                decoration: _inputDeco('물건 이름 *', context, colors, isDark),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Gaps.h12,
              CustomDropdownFormField<String>(
                value: _categoryName,
                decoration: _inputDeco('카테고리', context, colors, isDark),
                items: widget.categories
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
                    setState(() {
                      _categoryName = val;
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
                      controller: _priceController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: _inputDeco('예상 가격 (선택)', context, colors, isDark),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  Gaps.w8,
                  Expanded(
                    child: CustomDropdownFormField<String>(
                      value: _currency,
                      decoration: _inputDeco('통화', context, colors, isDark),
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
                          setState(() {
                            _currency = val;
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
              Gaps.h12,
              TextField(
                controller: _memoController,
                decoration: _inputDeco('메모 (선택)', context, colors, isDark),
                maxLines: 2,
                style: const TextStyle(fontSize: 13),
              ),
              Gaps.h20,
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: Colors.white,
                  padding: AppSpacing.v14,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppDecorations.borderMedium,
                  ),
                  elevation: 0,
                ),
                onPressed: () {
                  final name = _nameController.text.trim();
                  if (name.isEmpty) return;

                  final targetPrice = double.tryParse(_priceController.text);
                  final categoryKey = _getCategoryKey(_categoryName);
                  final memo = _memoController.text.trim();

                  widget.onSave(
                    name,
                    categoryKey,
                    targetPrice,
                    _currency,
                    memo.isEmpty ? '' : memo,
                    _selectedImage,
                  );
                  Navigator.pop(context);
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
  }
}

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../../data/models/trip_models.dart';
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

  Widget _buildImagePreview() {
    final imageUrl = widget.item?.imageUrl != null && widget.item!.imageUrl!.isNotEmpty
        ? toPublicStorageUrl(widget.item!.imageUrl)
        : null;

    if (_selectedImage != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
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
        borderRadius: BorderRadius.circular(16),
        child: CachedNetworkImage(
          imageUrl: imageUrl,
          height: 160,
          width: double.infinity,
          fit: BoxFit.cover,
          placeholder: (_, __) => Container(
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

  InputDecoration _inputDeco(String label, bool isDark) {
    return InputDecoration(
      filled: true,
      fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEdit = widget.item != null;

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
                    onTap: () => Navigator.pop(context),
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
              _buildImagePreview(),
              const SizedBox(height: 10),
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
                controller: _nameController,
                decoration: _inputDeco('물건 이름 *', isDark),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              CustomDropdownFormField<String>(
                value: _categoryName,
                decoration: _inputDeco('카테고리', isDark),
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
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _priceController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: _inputDeco('예상 가격 (선택)', isDark),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CustomDropdownFormField<String>(
                      value: _currency,
                      decoration: _inputDeco('통화', isDark),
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
              const SizedBox(height: 12),
              TextField(
                controller: _memoController,
                decoration: _inputDeco('메모 (선택)', isDark),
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

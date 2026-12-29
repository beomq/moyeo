import 'dart:async';
import 'dart:io';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/repositories/shopping_purchase_repository.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_borders.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/common_widgets/image_decode.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/core/theme/press_mark.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';
import '../../common_widgets/custom_dropdown.dart';

class ShoppingFormDialog extends StatefulWidget {
  final ShoppingItem? item;
  final String tripBaseCurrency;
  final List<String> categories;
  final Map<String, int> catalog;
  final String? target;
  final FutureOr<void> Function(
    String name,
    String categoryKey,
    String? targetPrice,
    String currency,
    String memo,
    File? imageFile,
  )
  onSave;

  const ShoppingFormDialog({
    super.key,
    this.item,
    this.target,
    this.catalog = const {},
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
  bool _saving = false;
  String? _error;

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
    _priceController = TextEditingController(text: widget.target);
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
    final picked = await sl<ImagePickerService>().pickSingleImage(source);
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        _selectedImage = picked;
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
          Text('이미지를 등록해보세요 (선택)', style: AppTextStyles.caption),
        ],
      ),
    );
  }

  Widget _buildImagePreview(BuildContext context) {
    final colors = AppColors.of(context);
    final imageUrl =
        widget.item?.imageUrl != null && widget.item!.imageUrl!.isNotEmpty
            ? pictureRef(widget.item!.imageUrl)
            : null;

    if (_selectedImage != null) {
      return ClipRRect(
        borderRadius: AppDecorations.borderLarge,
        child: SizedBox(
          height: 160,
          width: double.infinity,
          child: PickedPhoto(_selectedImage!),
        ),
      );
    }
    if (imageUrl != null && imageUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: AppDecorations.borderLarge,
        child: LayoutBuilder(
          builder:
              (context, constraints) => AppNetworkImage(
                imageUrl: imageUrl,
                width: constraints.maxWidth,
                height: 160,
                fit: BoxFit.cover,
                placeholder: Container(
                  height: 160,
                  color: colors.catBackground,
                  child: Icon(Icons.image, color: colors.textSecondary),
                ),
                errorWidget: _buildImagePlaceholder(context),
              ),
        ),
      );
    }
    return _buildImagePlaceholder(context);
  }

  InputDecoration _inputDeco(
    String label,
    BuildContext context,
    AppColorsExtension colors,
    bool isDark,
  ) {
    return InputDecoration(
      filled: true,
      fillColor: isDark ? colors.catBackground : colors.background,
      labelText: label,
      labelStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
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
    final media = MediaQuery.of(context);
    final metrics = AdaptiveLayout.of(context);
    final dialogInset = metrics.isCompact ? AppSpacing.s12 : AppSpacing.s24;

    return PopScope(
      canPop: !_saving,
      child: AbsorbPointer(
        absorbing: _saving,
        child: Dialog(
          insetPadding: EdgeInsets.fromLTRB(
            dialogInset,
            AppSpacing.s24,
            dialogInset,
            AppSpacing.s24,
          ),
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: AppDecorations.borderXLarge,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: metrics.isCompact ? double.infinity : 520,
              maxHeight:
                  media.size.height -
                  media.padding.vertical -
                  (AppSpacing.s24 * 2),
            ),
            child: SingleChildScrollView(
              child: TouchArea(
                padding: EdgeInsets.all(
                  metrics.isCompact ? AppSpacing.s16 : AppSpacing.s20,
                ),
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
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        TouchTarget(
                          child: PressInk(
                            onTap: () => Navigator.pop(context),
                            decoration: BoxDecoration(
                              color: colors.catBackground,
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.s4),
                              child: Icon(
                                Icons.close,
                                size: 16,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Gaps.h20,

                    // 이미지 선택
                    _buildImagePreview(context),
                    Gaps.h10,
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final stackButtons = constraints.maxWidth < 280;
                        final cameraButton = OutlinedButton.icon(
                          onPressed: () => _pickImage(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined, size: 18),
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
                          ).withPressMark(context),
                        );
                        final galleryButton = OutlinedButton.icon(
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
                          ).withPressMark(context),
                        );
                        if (stackButtons) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [cameraButton, Gaps.h8, galleryButton],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: cameraButton),
                            Gaps.w8,
                            Expanded(child: galleryButton),
                          ],
                        );
                      },
                    ),
                    Gaps.h16,

                    TextField(
                      controller: _nameController,
                      decoration: _inputDeco(
                        '물건 이름 *',
                        context,
                        colors,
                        isDark,
                      ),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Gaps.h12,
                    CustomDropdownFormField<String>(
                      value: _categoryName,
                      decoration: _inputDeco('카테고리', context, colors, isDark),
                      items:
                          widget.categories
                              .where((c) => c != '전체')
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(
                                    c,
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 13,
                                    ),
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
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final stackFields = constraints.maxWidth < 300;
                        final priceField = TextField(
                          controller: _priceController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: _inputDeco(
                            '예상 가격 (선택)',
                            context,
                            colors,
                            isDark,
                          ),
                          style: const TextStyle(fontSize: 14),
                        );
                        final currencyField = CustomDropdownFormField<String>(
                          value: _currency,
                          decoration: _inputDeco('통화', context, colors, isDark),
                          items: [
                            for (final code in {
                              _currency,
                              ...widget.catalog.keys,
                            })
                              DropdownMenuItem(
                                value: code,
                                child: Text(code, style: AppTextStyles.caption),
                              ),
                          ],
                          onChanged:
                              widget.item?.isPurchased == true
                                  ? null
                                  : (val) {
                                    if (val != null) {
                                      setState(() {
                                        _currency = val;
                                      });
                                    }
                                  },
                        );

                        if (stackFields) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [priceField, Gaps.h12, currencyField],
                          );
                        }

                        return Row(
                          children: [
                            Expanded(flex: 2, child: priceField),
                            Gaps.w8,
                            Expanded(child: currencyField),
                          ],
                        );
                      },
                    ),
                    Gaps.h12,
                    TextField(
                      controller: _memoController,
                      decoration: _inputDeco(
                        '메모 (선택)',
                        context,
                        colors,
                        isDark,
                      ),
                      maxLines: 2,
                      style: const TextStyle(fontSize: 13),
                    ),
                    Gaps.h20,
                    if (_error case final message?)
                      Text(message, style: TextStyle(color: colors.danger)),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.buttonBackground,
                        padding: AppSpacing.v14,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                        elevation: 0,
                      ),
                      onPressed:
                          _saving
                              ? null
                              : () async {
                                final name = _nameController.text.trim();
                                if (name.isEmpty || _saving) return;
                                final digits = widget.catalog[_currency];
                                if (digits == null) {
                                  setState(
                                    () => _error = '사용 가능한 통화를 선택해 주세요.',
                                  );
                                  return;
                                }
                                String? targetPrice;
                                try {
                                  final minor = shoppingMinor(
                                    _priceController.text,
                                    digits,
                                  );
                                  if (minor != null) {
                                    targetPrice = MoneyMinor.format(
                                      BigInt.parse(minor),
                                      exponent: digits,
                                    );
                                  }
                                } on FormatException {
                                  setState(
                                    () =>
                                        _error =
                                            '예상 가격을 확인해 주세요. 소수 $digits자리까지 입력할 수 있습니다.',
                                  );
                                  return;
                                }
                                final categoryKey = _getCategoryKey(
                                  _categoryName,
                                );
                                final memo = _memoController.text.trim();

                                setState(() => _saving = true);
                                try {
                                  await widget.onSave(
                                    name,
                                    categoryKey,
                                    targetPrice,
                                    _currency,
                                    memo,
                                    _selectedImage,
                                  );
                                  if (context.mounted) Navigator.pop(context);
                                } on Exception {
                                  if (mounted) {
                                    setState(() {
                                      _saving = false;
                                      _error = '저장하지 못했습니다. 목록과 권한을 확인해 주세요.';
                                    });
                                  }
                                }
                              },
                      child: Text(
                        _saving
                            ? '저장 중…'
                            : isEdit
                            ? '수정하기'
                            : '등록하기',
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
          ),
        ),
      ),
    );
  }
}

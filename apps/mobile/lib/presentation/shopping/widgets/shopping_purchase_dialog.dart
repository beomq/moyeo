import 'package:flutter/material.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/repositories/shopping_purchase_repository.dart';
import 'package:uuid/uuid.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/press_mark.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';

class ShoppingPurchaseDialog extends StatefulWidget {
  final ShoppingItem item;
  final void Function(double? actualPrice, bool addToExpense)? onConfirm;
  final Future<PurchaseOutcome> Function(PurchaseInput, String)? submit;
  final String? initialPrice;
  final String? base;
  final int? exponent;
  final bool canRegister;

  const ShoppingPurchaseDialog({
    super.key,
    required this.item,
    this.onConfirm,
    this.submit,
    this.initialPrice,
    this.base,
    this.exponent,
    this.canRegister = true,
  }) : assert((submit == null) != (onConfirm == null));

  @override
  State<ShoppingPurchaseDialog> createState() => _ShoppingPurchaseDialogState();
}

class _ShoppingPurchaseDialogState extends State<ShoppingPurchaseDialog> {
  late final TextEditingController _priceController;
  final _rate = TextEditingController();
  late bool _register;
  bool _saving = false;
  String? _error;
  PurchaseInput? _last;
  String? _key;
  bool get _foreign => widget.base != null && widget.base != widget.item.currency;
  int get _unit => FxQuote.unit(widget.item.currency, widget.base!);
  int get _digits => widget.exponent ?? (widget.item.currency == 'KRW' ? 0 : 2);

  String? get _quoteError {
    final text = _rate.text.trim();
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(text) ||
        !RegExp('[1-9]').hasMatch(text)) {
      return '실제 환율을 입력하거나 개인 지출 등록을 해제해 주세요.';
    }
    // The purchase RPC accepts 18 integer and 12 fractional digits per unit.
    final shift = _unit == 100 ? 2 : 0;
    final parts = text.split('.');
    if (parts.first.length > 18 + shift) return '환율의 정수 자릿수를 확인해 주세요.';
    if (parts.length == 2 && parts.last.length > 12 - shift) {
      return '환율은 소수 ${12 - shift}자리까지 입력할 수 있습니다.';
    }
    return null;
  }

  String? get _reference {
    if (widget.base != 'KRW' || _quoteError != null) return null;
    try {
      final minor = shoppingMinor(_priceController.text, _digits);
      if (minor == null || minor == '0') return null;
      final quote = DecimalRate.parse(_rate.text.trim());
      // Keep both inputs exact. Only a power of ten crosses into double.
      final won = FxQuote.krwCeiling(
        amount: MoneyMinor.format(
          BigInt.parse(minor) * quote.numerator,
          exponent: _digits,
        ),
        sourceRate: quote.denominator.toDouble() * _unit,
        krwRate: 1,
      );
      return won == null ? null : '약 ${CurrencyUtil.formatWon(won)}';
    } on FormatException {
      return null;
    }
  }

  void _edited(String _) => setState(() => _error = null);

  @override
  void initState() {
    super.initState();
    _register = widget.canRegister;
    _priceController = TextEditingController(text: widget.submit != null
        ? widget.initialPrice
        : widget.item.actualPriceText ?? widget.item.targetPriceText);
  }

  @override
  void dispose() {
    _priceController.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_saving) return;
    final digits = _digits;
    String? minor;
    try {
      minor = shoppingMinor(_priceController.text, digits);
      if (_register && (minor == null || minor == '0')) throw const FormatException();
    } on FormatException {
      setState(() => _error = '가격을 확인해 주세요. 소수 $digits자리까지 입력할 수 있습니다.'
          '${_register ? ' 개인 지출은 0보다 커야 합니다.' : ''}');
      return;
    }
    if (widget.onConfirm case final legacy?) {
      // Compatibility for standalone consumers, never used by TripShoppingTab.
      legacy(double.tryParse(_priceController.text), _register);
      Navigator.pop(context);
      return;
    }
    String? rate;
    if (_register) {
      if (_foreign) {
        if (_quoteError case final message?) {
          setState(() => _error = message);
          return;
        }
        rate = FxQuote.toPerUnit(
          _rate.text.trim(),
          widget.item.currency,
          widget.base!,
        );
      } else {
        rate = '1';
      }
    }
    final input = (minor: minor, register: _register, rate: rate);
    if (_last != input) {
      _last = input;
      _key = const Uuid().v4();
    }
    setState(() { _saving = true; _error = null; });
    try {
      final outcome = await widget.submit!(input, _key!);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, outcome);
      }
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is ShoppingFailure ? error.message : ShoppingPurchaseRepository.unconfirmed.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final media = MediaQuery.of(context);
    final metrics = AdaptiveLayout.of(context);
    final dialogInset = metrics.isCompact ? AppSpacing.s12 : AppSpacing.s24;
    final priceDecoration = InputDecoration(
      filled: true,
      fillColor: isDark ? colors.catBackground : colors.background,
      labelText: '실제 구매 가격 (${widget.item.currency})',
      labelStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: AppDecorations.borderMedium,
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s14,
        vertical: AppSpacing.s12,
      ),
    );

    return PopScope(canPop: !_saving, child: Dialog(
      insetPadding: EdgeInsets.fromLTRB(
        dialogInset,
        AppSpacing.s24,
        dialogInset,
        AppSpacing.s24,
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
                  onChanged: _edited,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: priceDecoration,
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
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Checkbox(
                            key: const ValueKey('shopping-add-to-expense'),
                            value: _register,
                            onChanged: !widget.canRegister || _saving ? null :
                                (value) => setState(() { _register = value == true; _error = null; }),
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
                                  widget.canRegister ? '작성자 소유의 나만 보기 경비로 생성됩니다.'
                                      : '조회자는 구매만 할 수 있습니다.',
                                  style: AppTextStyles.caption.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                ),
                if (_foreign && _register) ...[
                  Gaps.h12,
                  TextField(
                    controller: _rate,
                    onChanged: _edited,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontSize: 14),
                    decoration: priceDecoration.copyWith(
                      labelText:
                          '실제 환율 ($_unit ${widget.item.currency} → ${widget.base})',
                      helperText:
                          _reference ?? '환율이 없으면 등록을 해제하고 구매만 하세요.',
                      helperMaxLines: 3,
                      focusedBorder: OutlineInputBorder(
                        borderRadius: AppDecorations.borderMedium,
                        borderSide: BorderSide(color: colors.primary, width: 2),
                      ),
                    ),
                  ),
                ],
                if (_error case final message?) ...[
                  Gaps.h12,
                  Semantics(liveRegion: true, child: Text(message, style: TextStyle(color: colors.danger))),
                ],
                Gaps.h20,
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stackActions = constraints.maxWidth < 280;
                    final cancelButton = OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                        side: BorderSide(color: colors.border),
                        padding: AppSpacing.v14,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                      ).withPressMark(context),
                      child: const Text('취소'),
                    );
                    final confirmButton = ElevatedButton(
                      onPressed: _saving ? null : _confirm,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.buttonBackground,
                        padding: AppSpacing.v14,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderMedium,
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        _saving ? '저장 중…' : '확인',
                        style: const TextStyle(fontWeight: FontWeight.bold),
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
    ));
  }
}

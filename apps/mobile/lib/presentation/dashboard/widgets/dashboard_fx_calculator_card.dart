import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/presentation/common_widgets/app_skeleton.dart';
import 'package:moyeo/presentation/common_widgets/currency_selection_bottom_sheet.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';

class DashboardFxCalculatorCard extends StatelessWidget {
  const DashboardFxCalculatorCard({super.key, required this.state});

  final TripDashboardState state;

  @override
  Widget build(BuildContext context) {
    if (state.ratesLoading || state.destinationCurrenciesLoading) {
      return _buildSkeleton(context);
    }

    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasDestinationError = state.destinationCurrenciesError != null;
    final hasDestinations = state.destinationCurrencies.isNotEmpty;
    final tripCurrency = _selectedTripCurrency(state);
    final profileCurrency = state.userBaseCurrency.trim().toUpperCase();
    final quote = _quote(
      rates: state.rates,
      source: tripCurrency,
      target: profileCurrency,
    );
    final displayText =
        hasDestinationError
            ? '목적지 통화를 불러올 수 없습니다'
            : !hasDestinations
            ? '목적지를 추가해 주세요'
            : quote == null
            ? '환율 정보 없음'
            : '${quote.unit} $tripCurrency = ${quote.value} $profileCurrency';
    final subtitle =
        hasDestinationError
            ? '잠시 후 다시 시도해 주세요'
            : !hasDestinations
            ? '선택한 여행 도시가 없습니다'
            : '$tripCurrency → $profileCurrency';

    return GestureDetector(
      onTap: () => _showCalculatorBottomSheet(context),
      child: Container(
        constraints: const BoxConstraints(minHeight: 146),
        padding: AppSpacing.all16,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
          ),
          boxShadow:
              isDark
                  ? const []
                  : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color:
                        isDark
                            ? const Color(0xFF064E3B)
                            : const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '환율',
                    style: AppTextStyles.caption.copyWith(
                      fontWeight: FontWeight.bold,
                      color:
                          isDark
                              ? const Color(0xFF34D399)
                              : const Color(0xFF059669),
                    ),
                  ),
                ),
                Icon(
                  Icons.calculate_outlined,
                  size: 20,
                  color:
                      isDark
                          ? const Color(0xFF34D399)
                          : const Color(0xFF059669),
                ),
              ],
            ),
            Gaps.h12,
            Text(
              displayText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Gaps.h12,
            Row(
              children: [
                Expanded(
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Gaps.w6,
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 10,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSkeleton(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      constraints: const BoxConstraints(minHeight: 146),
      padding: AppSpacing.all16,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
        ),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AppSkeleton(width: 44, height: 22, borderRadius: 6),
              AppSkeleton(width: 20, height: 20, borderRadius: 6),
            ],
          ),
          Gaps.h16,
          AppSkeleton(width: 120, height: 22, borderRadius: 6),
          Gaps.h12,
          AppSkeleton(width: 90, height: 12, borderRadius: 6),
        ],
      ),
    );
  }

  void _showCalculatorBottomSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FxCalculatorBottomSheet(state: state),
    );
  }
}

class _FxCalculatorBottomSheet extends StatefulWidget {
  const _FxCalculatorBottomSheet({required this.state});

  final TripDashboardState state;

  @override
  State<_FxCalculatorBottomSheet> createState() =>
      _FxCalculatorBottomSheetState();
}

class _FxCalculatorBottomSheetState extends State<_FxCalculatorBottomSheet> {
  late final TextEditingController _amountController;
  late String _tripCurrency;
  bool _tripIsSource = true;
  String? _converted;

  String get _profileCurrency =>
      widget.state.userBaseCurrency.trim().toUpperCase();
  String get _sourceCurrency =>
      _tripIsSource ? _tripCurrency : _profileCurrency;
  String get _targetCurrency =>
      _tripIsSource ? _profileCurrency : _tripCurrency;

  @override
  void initState() {
    super.initState();
    final normalized = normalizeDashboardCurrencySelection(
      currencies: widget.state.destinationCurrencies,
      sourceCurrency: widget.state.sourceCurrency,
      targetCurrency: widget.state.targetCurrency,
    );
    _tripCurrency = normalized.source;
    // A fresh sample is the standard quotation quantity; later swaps and
    // currency changes keep whatever principal the person typed.
    _amountController = TextEditingController(
      text: '${FxQuote.unit(_sourceCurrency, _targetCurrency)}',
    );
    _converted = _conversion();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  String? _conversion() {
    final rates = widget.state.rates;
    final rate = _crossRate(
      rates: rates,
      source: _sourceCurrency,
      target: _targetCurrency,
    );
    if (rate == null) return null;
    final raw = _amountController.text.trim();
    if (raw.contains(',') && !_groupedAmount.hasMatch(raw)) return null;
    final text = raw.replaceAll(',', '');
    final input = double.tryParse(text);
    if (input == null || !input.isFinite) return null;
    final converted = input * rate;
    if (!converted.isFinite) return null;
    if (_targetCurrency == 'KRW') {
      // The double product checks range only; keep the exact decimal for won.
      final won = _krwCeiling(rates!, _sourceCurrency, _exactAmount(text));
      return won == null ? null : '$won KRW';
    }
    return _formatAmount(converted, _targetCurrency);
  }

  void _recalculate() => setState(() {
    _converted = _conversion();
  });

  Future<void> _selectTripCurrency() async {
    final selected = await showCurrencySelectionBottomSheet(
      context: context,
      currencies: widget.state.destinationCurrencies,
      selectedCurrency: _tripCurrency,
      title: '여행 통화 선택',
    );
    if (!mounted || selected == null) return;
    setState(() {
      _tripCurrency = selected;
      _converted = _conversion();
    });
  }

  void _swapCurrencies() {
    setState(() {
      _tripIsSource = !_tripIsSource;
      _converted = _conversion();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final currencies = widget.state.destinationCurrencies;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s24,
        AppSpacing.s16,
        AppSpacing.s24,
        AppSpacing.s24 + bottomInset,
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('환율 계산기', style: AppTextStyles.titleMedium),
                    ),
                    IconButton(
                      tooltip: '닫기',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                if (currencies.isEmpty) ...[
                  Gaps.h24,
                  Icon(
                    widget.state.destinationCurrenciesError == null
                        ? Icons.location_off_outlined
                        : Icons.cloud_off_outlined,
                    size: 42,
                    color: colors.textSecondary,
                  ),
                  Gaps.h16,
                  Text(
                    widget.state.destinationCurrenciesError == null
                        ? '환율 계산을 사용하려면 여행 목적지를 추가해 주세요.'
                        : '여행 목적지 통화를 확인할 수 없습니다. 잠시 후 다시 시도해 주세요.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  Gaps.h24,
                ] else ...[
                  Gaps.h12,
                  _CurrencyAmountBox(
                    dark: isDark,
                    currencyKey: const ValueKey('fx-source-currency'),
                    currency: _sourceCurrency,
                    onCurrencyTap: _tripIsSource ? _selectTripCurrency : null,
                    child: TextField(
                      controller: _amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textAlign: TextAlign.end,
                      style: AppTextStyles.titleMedium.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: '0',
                      ),
                      onChanged: (_) => _recalculate(),
                    ),
                  ),
                  Center(
                    child: IconButton.filled(
                      key: const ValueKey('fx-swap-currencies'),
                      tooltip: '통화 바꾸기',
                      onPressed: _swapCurrencies,
                      icon: const Icon(Icons.swap_vert_rounded),
                    ),
                  ),
                  _CurrencyAmountBox(
                    dark: isDark,
                    currencyKey: const ValueKey('fx-target-currency'),
                    currency: _targetCurrency,
                    onCurrencyTap: _tripIsSource ? null : _selectTripCurrency,
                    child: Padding(
                      padding: AppSpacing.v12,
                      child: Text(
                        _converted ?? '환율 정보 없음',
                        textAlign: TextAlign.end,
                        style: AppTextStyles.titleMedium.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color:
                              _converted == null
                                  ? colors.textSecondary
                                  : colors.primary,
                        ),
                      ),
                    ),
                  ),
                  Gaps.h20,
                  Builder(
                    builder: (context) {
                      final quote = _quote(
                        rates: widget.state.rates,
                        source: _sourceCurrency,
                        target: _targetCurrency,
                      );
                      return Text(
                        quote == null
                            ? '환율 정보 없음'
                            : '${quote.unit} $_sourceCurrency ≈ ${quote.value} $_targetCurrency',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CurrencyAmountBox extends StatelessWidget {
  const _CurrencyAmountBox({
    required this.dark,
    required this.currencyKey,
    required this.currency,
    required this.onCurrencyTap,
    required this.child,
  });

  final bool dark;
  final Key currencyKey;
  final String currency;
  final VoidCallback? onCurrencyTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: AppSpacing.all16,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1E1E24) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          InkWell(
            key: currencyKey,
            borderRadius: BorderRadius.circular(12),
            onTap: onCurrencyTap,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    currency,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Gaps.w4,
                  Icon(
                    onCurrencyTap == null
                        ? Icons.person_outline_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: onCurrencyTap == null ? colors.textSecondary : null,
                  ),
                ],
              ),
            ),
          ),
          Gaps.w12,
          Expanded(child: child),
        ],
      ),
    );
  }
}

String _selectedTripCurrency(TripDashboardState state) {
  if (state.destinationCurrencies.contains(state.sourceCurrency)) {
    return state.sourceCurrency;
  }
  if (state.destinationCurrencies.contains(state.targetCurrency)) {
    return state.targetCurrency;
  }
  return state.destinationCurrencies.firstOrNull ?? '';
}

double? _crossRate({
  required Map<String, double>? rates,
  required String source,
  required String target,
}) {
  if (source.isEmpty || target.isEmpty) return null;
  final sourceRate = rates?[source];
  final targetRate = rates?[target];
  if (sourceRate == null ||
      targetRate == null ||
      !sourceRate.isFinite ||
      !targetRate.isFinite ||
      sourceRate <= 0 ||
      targetRate <= 0) {
    return null;
  }
  final result = targetRate / sourceRate;
  return result.isFinite && result > 0 ? result : null;
}

/// [source]'s Korean standard quotation unit and its value in [target].
/// KRW is rounded up to whole won from the unrounded rate; other targets
/// keep the existing rate precision.
({int unit, String value})? _quote({
  required Map<String, double>? rates,
  required String source,
  required String target,
}) {
  final rate = _crossRate(rates: rates, source: source, target: target);
  if (rate == null) return null;
  final unit = FxQuote.unit(source, target);
  final quoted = rate * unit;
  if (!quoted.isFinite) return null;
  final value =
      target == 'KRW'
          ? _krwCeiling(rates!, source, '$unit')?.toString()
          : _formatRate(quoted);
  return value == null ? null : (unit: unit, value: value);
}

/// Whole won for an actual [amount] of [source], rounded up once from the
/// unrounded table rates and never from a rounded quote. [rates] must have
/// passed [_crossRate] already.
BigInt? _krwCeiling(Map<String, double> rates, String source, String amount) =>
    FxQuote.krwCeiling(
      amount: amount,
      sourceRate: rates[source]!,
      krwRate: rates['KRW']!,
    );

final _groupedAmount = RegExp(r'^[+-]?\d{1,3}(?:,\d{3})+(?:\.\d*)?$');

/// The typed [text] as an exact decimal, keeping the forms the double parse
/// accepted (".5", "5.", "+5", surrounding spaces) without rounding them.
String _exactAmount(String text) {
  final match = RegExp(r'^\s*([+-]?)(\d*)(?:\.(\d*))?\s*$').firstMatch(text);
  if (match == null) return text;
  final whole = match[2]!;
  final fraction = match[3] ?? '';
  if (whole.isEmpty && fraction.isEmpty) return text;
  return '${match[1] == '-' ? '-' : ''}${whole.isEmpty ? '0' : whole}'
      '${fraction.isEmpty ? '' : '.$fraction'}';
}

String _formatRate(double rate) {
  if (rate >= 100) return rate.toStringAsFixed(2);
  if (rate >= 1) return rate.toStringAsFixed(4);
  return rate.toStringAsPrecision(4);
}

String _formatAmount(double amount, String currency) {
  final decimals = currency == 'JPY' || currency == 'VND' ? 0 : 2;
  return '${amount.toStringAsFixed(decimals)} $currency';
}

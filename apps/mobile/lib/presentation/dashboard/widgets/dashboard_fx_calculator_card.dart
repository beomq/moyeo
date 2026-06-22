import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/currency_util.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';

class DashboardFxCalculatorCard extends StatelessWidget {
  final TripDashboardState state;

  const DashboardFxCalculatorCard({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (state.ratesLoading) {
      return Container(
        height: 146,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161619) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
          ),
          boxShadow:
              isDark
                  ? []
                  : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
        ),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.of(context).primary,
            ),
          ),
        ),
      );
    }

    final userBase = state.userBaseCurrency;
    final target = state.targetCurrency;

    final rateText = CurrencyUtil.formatRate(
      base: userBase,
      target: target,
      rates: state.rates,
    );
    final bool isFallback = rateText.isEmpty;
    final String displayText = isFallback ? '환율 정보 없음' : rateText;
    const String currencyTitle = "환율";

    return GestureDetector(
      onTap: () => _showCalculatorBottomSheet(context),
      child: Container(
        height: 146,
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161619) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
          ),
          boxShadow:
              isDark
                  ? []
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
                    currencyTitle,
                    style: TextStyle(
                      fontSize: 10,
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
            const SizedBox(height: 12),
            Text(
              displayText,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: AppColors.of(context).textPrimary,
              ),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isFallback ? '오프라인 기준 환율' : '$target → $userBase 기준',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 10,
                  color: AppColors.of(context).textSecondary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showCalculatorBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _FxCalculatorBottomSheet(state: state),
    );
  }
}

class _FxCalculatorBottomSheet extends StatefulWidget {
  final TripDashboardState state;

  const _FxCalculatorBottomSheet({required this.state});

  @override
  State<_FxCalculatorBottomSheet> createState() =>
      _FxCalculatorBottomSheetState();
}

class _FxCalculatorBottomSheetState extends State<_FxCalculatorBottomSheet> {
  late String _srcCurrency;
  late String _dstCurrency;
  final TextEditingController _amountController = TextEditingController(
    text: "1000",
  );
  double _convertedAmount = 0.0;

  final Map<String, String> _currencyNames = {
    'KRW': '🇰🇷 대한민국 원 (KRW)',
    'JPY': '🇯🇵 일본 엔 (JPY)',
    'USD': '🇺🇸 미국 달러 (USD)',
    'CNY': '🇨🇳 중국 위안 (CNY)',
    'TWD': '🇹🇼 대만 달러 (TWD)',
    'THB': '🇹🇭 태국 바트 (THB)',
    'EUR': '🇪🇺 유럽 유로 (EUR)',
  };

  @override
  void initState() {
    super.initState();
    _srcCurrency = widget.state.userBaseCurrency;
    _dstCurrency = widget.state.targetCurrency;
    _calculateExchange();
  }

  void _calculateExchange() {
    final double? input = double.tryParse(
      _amountController.text.replaceAll(',', ''),
    );
    if (input == null || widget.state.rates == null) {
      setState(() {
        _convertedAmount = 0.0;
      });
      return;
    }

    final double srcRate = widget.state.rates![_srcCurrency] ?? 1.0;
    final double dstRate = widget.state.rates![_dstCurrency] ?? 1.0;

    // rates are relative to state.userBaseCurrency
    // 1 userBaseCurrency = rates[currency] units
    // e.g., if userBase is KRW, rates['JPY'] = 0.11 (1 KRW = 0.11 JPY)
    // Formula to convert Src -> Dst:
    // UserBaseAmount = SrcAmount / rates[Src]
    // DstAmount = UserBaseAmount * rates[Dst] = SrcAmount * rates[Dst] / rates[Src]
    setState(() {
      _convertedAmount = input * dstRate / srcRate;
    });
  }

  void _swapCurrencies() {
    setState(() {
      final temp = _srcCurrency;
      _srcCurrency = _dstCurrency;
      _dstCurrency = temp;
    });
    _calculateExchange();
  }

  void _showCurrencySelector(bool isSrc) {
    final availableCurrencies =
        widget.state.rates?.keys.toList() ??
        ['KRW', 'JPY', 'USD', 'CNY', 'TWD', 'THB', 'EUR'];

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isSrc ? '기준 통화 선택' : '환산 통화 선택',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.of(context).textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: availableCurrencies.length,
                  itemBuilder: (context, index) {
                    final curr = availableCurrencies[index];
                    final name = _currencyNames[curr] ?? curr;
                    final isSelected =
                        isSrc ? _srcCurrency == curr : _dstCurrency == curr;

                    return ListTile(
                      title: Text(
                        name,
                        style: TextStyle(
                          fontWeight:
                              isSelected ? FontWeight.bold : FontWeight.normal,
                          color:
                              isSelected
                                  ? AppColors.of(context).primary
                                  : AppColors.of(context).textPrimary,
                        ),
                      ),
                      trailing:
                          isSelected
                              ? Icon(
                                Icons.check,
                                color: AppColors.of(context).primary,
                              )
                              : null,
                      onTap: () {
                        setState(() {
                          if (isSrc) {
                            _srcCurrency = curr;
                          } else {
                            _dstCurrency = curr;
                          }
                        });
                        _calculateExchange();
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _currencySymbol(String curr) {
    if (curr == 'KRW') return '₩';
    if (curr == 'JPY') return '¥';
    if (curr == 'USD') return '\$';
    if (curr == 'EUR') return '€';
    if (curr == 'CNY') return '¥';
    return curr;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      margin: EdgeInsets.only(
        top:
            80 + bottomInset > MediaQuery.of(context).size.height - 400
                ? 80
                : 0,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: 24 + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '실시간 환율 계산기 💱',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.of(context).textPrimary,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.close,
                    color: AppColors.of(context).textSecondary,
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Base Currency (Source) Input Box
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color:
                      isDark ? const Color(0xFF2A2A38) : Colors.grey.shade200,
                ),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => _showCurrencySelector(true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF161619) : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Row(
                        children: [
                          Text(
                            _srcCurrency,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: AppColors.of(context).textPrimary,
                      ),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: "0.0",
                        prefixText: '${_currencySymbol(_srcCurrency)} ',
                        prefixStyle: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark
                                  ? Colors.grey.shade400
                                  : Colors.grey.shade600,
                        ),
                      ),
                      onChanged: (val) => _calculateExchange(),
                    ),
                  ),
                ],
              ),
            ),

            // Swap Button Row
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 8),
                child: FloatingActionButton.small(
                  onPressed: _swapCurrencies,
                  backgroundColor: AppColors.of(context).primary,
                  foregroundColor: Colors.white,
                  elevation: 2,
                  child: const Icon(Icons.swap_vert_rounded, size: 20),
                ),
              ),
            ),

            // Target Currency (Destination) Display Box
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color:
                      isDark ? const Color(0xFF2A2A38) : Colors.grey.shade200,
                ),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => _showCurrencySelector(false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF161619) : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Row(
                        children: [
                          Text(
                            _dstCurrency,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12.0),
                      child: Text(
                        '${_currencySymbol(_dstCurrency)} ${_convertedAmount.toStringAsFixed(_dstCurrency == "KRW" || _dstCurrency == "JPY" ? 0 : 2)}',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: AppColors.of(context).primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),
            // Exchange Info footer
            if (widget.state.rates != null)
              Center(
                child: Text(
                  '현재 환율: 1 ${_currencySymbol(_srcCurrency)} ≈ ${(widget.state.rates![_dstCurrency]! / widget.state.rates![_srcCurrency]!).toStringAsFixed(4)} $_dstCurrency',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class MyPageFxRateResolution {
  final Map<String, double> rates;
  final Set<String> fallbackCurrencies;

  const MyPageFxRateResolution({
    required this.rates,
    required this.fallbackCurrencies,
  });

  // Rounding 1 / rate to double can add a won when the total is displayed.
  Map<String, double> get referenceWon => {
    for (final currency in fallbackCurrencies)
      currency: _krwReferenceRates[currency]!,
  };
}

/// Reference values in KRW per one unit of currency.
///
/// They are intentionally limited to the app's common supported currencies.
/// Unknown currencies remain strict errors in the statistics calculator.
const _krwReferenceRates = <String, double>{
  'KRW': 1,
  'JPY': 9.1,
  'USD': 1350,
  'EUR': 1450,
};

MyPageFxRateResolution resolveMyPageFxRates({
  required String userBaseCurrency,
  required Set<String> requiredCurrencies,
  required Map<String, double> liveRates,
}) {
  final normalizedBase = userBaseCurrency.trim().toUpperCase();
  final resolvedRates = <String, double>{};
  for (final entry in liveRates.entries) {
    final currency = entry.key.trim().toUpperCase();
    final rate = entry.value;
    if (currency.isNotEmpty && rate.isFinite && rate > 0) {
      resolvedRates[currency] = rate;
    }
  }

  final fallbackCurrencies = <String>{};
  final baseKrwRate = _krwReferenceRates[normalizedBase];
  for (final rawCurrency in requiredCurrencies) {
    final currency = rawCurrency.trim().toUpperCase();
    if (currency.isEmpty || resolvedRates.containsKey(currency)) continue;

    final targetKrwRate = _krwReferenceRates[currency];
    if (baseKrwRate == null || targetKrwRate == null) continue;

    resolvedRates[currency] = baseKrwRate / targetKrwRate;
    fallbackCurrencies.add(currency);
  }

  return MyPageFxRateResolution(
    rates: Map.unmodifiable(resolvedRates),
    fallbackCurrencies: Set.unmodifiable(fallbackCurrencies),
  );
}

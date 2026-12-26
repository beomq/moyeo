import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';

const _categoryNames = ['식비', '쇼핑', '교통', '숙박', '기타'];

class MyPageStatsCalculation {
  final double totalSpending;
  final Map<String, double> categorySpending;

  const MyPageStatsCalculation({
    required this.totalSpending,
    required this.categorySpending,
  });
}

class MyPageStatsCalculationException implements Exception {
  final String message;

  const MyPageStatsCalculationException(this.message);

  @override
  String toString() => message;
}

Set<String> requiredPersonalBurdenCurrencies({
  required List<TripWorkspace> workspaces,
  required String userId,
  required String userBaseCurrency,
}) {
  final normalizedBase = userBaseCurrency.trim().toUpperCase();
  final requiredCurrencies = <String>{};
  for (final workspace in workspaces) {
    final tripCurrency = workspace.trip.baseCurrency.trim().toUpperCase();
    if (tripCurrency == normalizedBase) continue;
    for (final expense in workspace.expenses) {
      final burden = calculatePersonalBurden(expense: expense, userId: userId);
      if (burden != 0) {
        requiredCurrencies.add(tripCurrency);
        break;
      }
    }
  }
  return requiredCurrencies;
}

MyPageStatsCalculation calculateMyPageStats({
  required List<TripWorkspace> workspaces,
  required String userId,
  required String userBaseCurrency,
  required Map<String, double> rates,
}) => calculateProfileSpending(
  burdens: [
    for (final workspace in workspaces)
      for (final expense in workspace.expenses)
        (
          title: expense.title,
          currency: workspace.trip.baseCurrency.trim().toUpperCase(),
          amount: calculatePersonalBurden(expense: expense, userId: userId),
        ),
  ],
  userBaseCurrency: userBaseCurrency,
  rates: rates,
);

MyPageStatsCalculation calculateProfileSpending({
  required Iterable<({String title, String currency, double amount})> burdens,
  required String userBaseCurrency,
  required Map<String, double> rates,
  Map<String, double> referenceWon = const {},
}) {
  final normalizedBase = userBaseCurrency.trim().toUpperCase();
  final categorySpending = <String, double>{
    for (final category in _categoryNames) category: 0,
  };
  final won = <String, KrwTotal>{};
  var totalSpending = 0.0;

  for (final burden in burdens) {
    if (burden.amount == 0) continue;
    final currency = burden.currency;
    final rate = currency == normalizedBase ? 1.0 : rates[currency];
    if (rate == null || !rate.isFinite || rate <= 0) {
      throw MyPageStatsCalculationException(
        '$currency 환율 정보가 없어 내 여행비를 계산할 수 없습니다.',
      );
    }
    if (!burden.amount.isFinite) {
      throw const MyPageStatsCalculationException('환율 정보를 확인해 주세요.');
    }
    final category = _categoryForTitle(burden.title);
    if (normalizedBase == 'KRW') {
      final reference = referenceWon[currency];
      (won[category] ??= KrwTotal()).add(
        burden.amount,
        sourceRate: reference == null ? rate : 1,
        krwRate: reference ?? 1,
      );
    } else {
      final converted = burden.amount / rate;
      totalSpending += converted;
      categorySpending[category] = categorySpending[category]! + converted;
    }
  }

  if (won.isNotEmpty) {
    final total = KrwTotal();
    for (final entry in won.entries) {
      total.addAll(entry.value);
      categorySpending[entry.key] = entry.value.amount;
    }
    totalSpending = total.amount;
  }
  if (!totalSpending.isFinite) {
    throw const MyPageStatsCalculationException('환율 정보를 확인해 주세요.');
  }
  return MyPageStatsCalculation(
    totalSpending: totalSpending,
    categorySpending: categorySpending,
  );
}

String _categoryForTitle(String rawTitle) {
  final title = rawTitle.toLowerCase();
  if (_containsAny(title, const ['먹', '식', '야끼니꾸', '라멘', '카페', '밥', '디저트'])) {
    return '식비';
  }
  if (_containsAny(title, const ['쇼핑', '돈키호테', '마트', '선물', '편의점'])) {
    return '쇼핑';
  }
  if (_containsAny(title, const [
    '주유',
    '차',
    '렌트',
    '택시',
    '기차',
    '항공',
    '비행기',
    '버스',
  ])) {
    return '교통';
  }
  if (_containsAny(title, const ['호텔', '에어비앤비', '숙소', '민박'])) {
    return '숙박';
  }
  return '기타';
}

bool _containsAny(String value, List<String> candidates) =>
    candidates.any(value.contains);

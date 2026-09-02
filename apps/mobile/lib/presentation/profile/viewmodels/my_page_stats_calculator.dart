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
}) {
  final normalizedBase = userBaseCurrency.trim().toUpperCase();
  final categorySpending = <String, double>{
    for (final category in _categoryNames) category: 0,
  };
  var totalSpending = 0.0;

  for (final workspace in workspaces) {
    final tripCurrency = workspace.trip.baseCurrency.trim().toUpperCase();
    for (final expense in workspace.expenses) {
      final burden = calculatePersonalBurden(expense: expense, userId: userId);
      if (burden == 0) continue;

      final converted = _convertStrict(
        amount: burden,
        fromCurrency: tripCurrency,
        userBaseCurrency: normalizedBase,
        rates: rates,
      );
      totalSpending += converted;
      final category = _categoryForTitle(expense.title);
      categorySpending[category] = categorySpending[category]! + converted;
    }
  }

  return MyPageStatsCalculation(
    totalSpending: totalSpending,
    categorySpending: categorySpending,
  );
}

double _convertStrict({
  required double amount,
  required String fromCurrency,
  required String userBaseCurrency,
  required Map<String, double> rates,
}) {
  if (fromCurrency == userBaseCurrency) return amount;
  final rate = rates[fromCurrency];
  if (rate == null || !rate.isFinite || rate <= 0) {
    throw MyPageStatsCalculationException(
      '$fromCurrency 환율 정보가 없어 내 여행비를 계산할 수 없습니다.',
    );
  }
  return amount / rate;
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

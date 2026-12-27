import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_calculator.dart';

void main() {
  for (final amounts in [
    [3.45],
    [0.02, 3.43],
  ]) {
    test('USD $amounts 합산 시 정확히 5,000원인 환산액에 1원이 더해지지 않는다', () {
      final result = calculateProfileSpending(
        burdens: [
          for (final amount in amounts)
            (title: '식사', currency: 'USD', amount: amount),
        ],
        userBaseCurrency: 'KRW',
        rates: const {'USD': 0.00069},
      );

      expect(result.totalSpending, 5000);
      expect(result.categorySpending['식비'], 5000);
    });
  }

  test('달러 프로필에서 엔화 금액을 나눠 더해도 0.035달러가 줄지 않는다', () {
    final result = calculateProfileSpending(
      burdens: const [
        (title: '식사', currency: 'JPY', amount: 3),
        (title: '식사', currency: 'JPY', amount: 0.5),
      ],
      userBaseCurrency: 'USD',
      rates: const {'JPY': 100},
    );

    expect(result.totalSpending, 0.035);
    expect(result.categorySpending['식비'], 0.035);
    expect(result.totalSpending.toStringAsFixed(2), '0.04');
  });

  test('달러 프로필의 엔화 247엔은 합계와 식비 모두 1.24달러다', () {
    final result = calculateProfileSpending(
      burdens: const [(title: '식사', currency: 'JPY', amount: 247)],
      userBaseCurrency: 'USD',
      rates: const {'JPY': 200},
    );

    for (final amount in [
      result.totalSpending,
      result.categorySpending['식비']!,
    ]) {
      expect(amount, 1.235);
      expect(CurrencyUtil.formatAmount(amount, 'USD'), r'$1.24');
    }
  });

  test('달러로 바꾼 금액은 정확한 분수를 반올림한 센트와 같다', () {
    for (final (rate, over, under) in [
      (200.0, 200, 1),
      (125.0, 125, 1),
      (160.0, 160, 1),
      (0.92, 92, 100),
    ]) {
      for (var amount = 1; amount <= 120; amount++) {
        final total =
            calculateProfileSpending(
              burdens: [
                (title: '식사', currency: 'JPY', amount: amount.toDouble()),
              ],
              userBaseCurrency: 'USD',
              rates: {'JPY': rate},
            ).totalSpending;
        final cents = (200 * amount * under + over) ~/ (2 * over);
        expect(
          CurrencyUtil.formatAmount(total, 'USD'),
          '\$${cents ~/ 100}.${'${cents % 100}'.padLeft(2, '0')}',
          reason: '$amount / $rate',
        );
      }
    }
  });

  test('자릿수가 많은 환율을 여럿 더해도 반 센트를 올린다', () {
    const rates = {
      'JPY': 200.0,
      'EUR': 0.921345,
      'THB': 33.712345,
      'CNY': 7.123457,
    };
    final result = calculateProfileSpending(
      burdens: [
        for (final MapEntry(:key, :value) in rates.entries)
          (title: '식사', currency: key, amount: key == 'JPY' ? 161 : value),
      ],
      userBaseCurrency: 'USD',
      rates: rates,
    );

    expect(result.totalSpending, 3.805);
    expect(CurrencyUtil.formatAmount(result.totalSpending, 'USD'), r'$3.81');
  });

  test('실수로 정확히 셀 수 없는 큰 원화 합계도 그대로 더한다', () {
    final result = calculateProfileSpending(
      burdens: const [
        (title: '식사', currency: 'KRW', amount: 9007199254740992),
        (title: '식사', currency: 'KRW', amount: 9007199254740992),
        (title: '식사', currency: 'KRW', amount: 1000),
      ],
      userBaseCurrency: 'KRW',
      rates: const {},
    );

    expect(
      CurrencyUtil.formatAmount(result.totalSpending, 'KRW'),
      '₩18,014,398,509,482,984',
    );
  });

  test('분자와 분모가 실수의 한도를 넘어도 합계를 낸다', () {
    final result = calculateProfileSpending(
      burdens: const [
        (title: '식사', currency: 'JPY', amount: 3e-300),
        (title: '식사', currency: 'EUR', amount: 5),
      ],
      userBaseCurrency: 'USD',
      rates: const {'JPY': 7e300, 'EUR': 2},
    );

    expect(result.totalSpending, 2.5);
  });

  test('다른 통화의 식비와 교통비는 각각 올리지 않고 원화로 합산한다', () {
    final result = calculateProfileSpending(
      burdens: const [
        (title: '식사', currency: 'USD', amount: 0.23),
        (title: '택시', currency: 'JPY', amount: 2.0),
      ],
      userBaseCurrency: 'KRW',
      rates: const {'USD': 0.00069, 'JPY': 0.12},
    );

    expect(result.totalSpending, 350);
    expect(result.categorySpending['식비'], closeTo(1000 / 3, 1e-10));
    expect(result.categorySpending['교통'], closeTo(50 / 3, 1e-10));
  });

  group('calculateMyPageStats', () {
    test('one-member personal burden matches the historical gross total', () {
      final result = calculateMyPageStats(
        workspaces: [
          _workspace(
            expenses: [
              _expense(
                title: '저녁 식사',
                amountBase: 120000,
                splitMembers: const ['me'],
                splits: const {'me': 120000},
              ),
            ],
          ),
        ],
        userId: 'me',
        userBaseCurrency: 'KRW',
        rates: const {},
      );

      expect(result.totalSpending, 120000);
      expect(result.categorySpending['식비'], 120000);
    });

    test('uses equal and custom personal shares, not gross amounts', () {
      final result = calculateMyPageStats(
        workspaces: [
          _workspace(
            expenses: [
              _expense(
                title: '저녁 식사',
                amountBase: 120000,
                splitMembers: const ['me', 'a', 'b'],
                splits: const {'me': 40000, 'a': 40000, 'b': 40000},
              ),
              _expense(
                title: '편의점 선물',
                amountBase: 90000,
                splitType: 'custom',
                splitMembers: const ['me', 'a'],
                splits: const {'me': 25000, 'a': 65000},
              ),
            ],
          ),
        ],
        userId: 'me',
        userBaseCurrency: 'KRW',
        rates: const {},
      );

      expect(result.totalSpending, 65000);
      expect(result.categorySpending['식비'], 40000);
      expect(result.categorySpending['쇼핑'], 25000);
      expect(
        result.categorySpending.values.fold<double>(
          0,
          (sum, value) => sum + value,
        ),
        closeTo(result.totalSpending, 0.000001),
      );
    });

    test(
      'excludes absent, deposit, common, and another user private costs',
      () {
        final result = calculateMyPageStats(
          workspaces: [
            _workspace(
              expenses: [
                _expense(
                  title: '미배분',
                  amountBase: 100,
                  splits: const {'me': 100},
                ),
                _expense(
                  title: '입금',
                  amountBase: 200,
                  isDeposit: true,
                  splitMembers: const ['me'],
                  splits: const {'me': 200},
                ),
                _expense(
                  title: '공금',
                  amountBase: 300,
                  paymentType: 'common',
                  splitMembers: const ['me'],
                  splits: const {'me': 300},
                ),
                _expense(
                  title: '타인 비공개',
                  amountBase: 400,
                  paymentType: 'private',
                  paidBy: 'other',
                ),
              ],
            ),
          ],
          userId: 'me',
          userBaseCurrency: 'KRW',
          rates: const {},
        );

        expect(result.totalSpending, 0);
        expect(
          result.categorySpending.values.every((value) => value == 0),
          isTrue,
        );
      },
    );

    test(
      'includes own private cost and ignores settlement completion flags',
      () {
        final result = calculateMyPageStats(
          workspaces: [
            _workspace(
              expenses: [
                _expense(
                  title: '비공개 쇼핑',
                  amountBase: 25000,
                  paymentType: 'private',
                ),
                _expense(
                  title: '호텔',
                  amountBase: 100000,
                  splitMembers: const ['me', 'other'],
                  splits: const {'me': 30000, 'other': 70000},
                  settledSplits: const {'me': true, 'other': true},
                  settlementStatus: 'settled',
                ),
              ],
            ),
          ],
          userId: 'me',
          userBaseCurrency: 'KRW',
          rates: const {},
        );

        expect(result.totalSpending, 55000);
        expect(result.categorySpending['쇼핑'], 25000);
        expect(result.categorySpending['숙박'], 30000);
      },
    );

    test('allocates first and then converts the selected burden', () {
      final result = calculateMyPageStats(
        workspaces: [
          _workspace(
            baseCurrency: 'JPY',
            expenses: [
              _expense(
                title: '라멘',
                amountBase: 3000,
                splitMembers: const ['me', 'a', 'b'],
                splits: const {'me': 1000, 'a': 1000, 'b': 1000},
              ),
            ],
          ),
        ],
        userId: 'me',
        userBaseCurrency: 'KRW',
        rates: const {'JPY': 0.1},
      );

      expect(result.totalSpending, 10000);
      expect(result.categorySpending['식비'], 10000);
    });

    test('reports missing and zero rates only for included nonzero burden', () {
      final workspace = _workspace(
        baseCurrency: 'JPY',
        expenses: [
          _expense(
            amountBase: 1000,
            splitMembers: const ['me'],
            splits: const {'me': 1000},
          ),
        ],
      );

      expect(
        () => calculateMyPageStats(
          workspaces: [workspace],
          userId: 'me',
          userBaseCurrency: 'KRW',
          rates: const {},
        ),
        throwsA(isA<MyPageStatsCalculationException>()),
      );
      expect(
        () => calculateMyPageStats(
          workspaces: [workspace],
          userId: 'me',
          userBaseCurrency: 'KRW',
          rates: const {'JPY': 0},
        ),
        throwsA(isA<MyPageStatsCalculationException>()),
      );

      final zeroBurdenWorkspace = _workspace(
        baseCurrency: 'JPY',
        expenses: [_expense(amountBase: 1000, paymentType: 'common')],
      );
      expect(
        requiredPersonalBurdenCurrencies(
          workspaces: [zeroBurdenWorkspace],
          userId: 'me',
          userBaseCurrency: 'KRW',
        ),
        isEmpty,
      );
    });
  });
}

TripWorkspace _workspace({
  String baseCurrency = 'KRW',
  List<Expense> expenses = const [],
}) {
  return TripWorkspace(
    trip: Trip(
      id: 'trip-$baseCurrency',
      title: '테스트 여행',
      startDate: '2026-01-01',
      endDate: '2026-01-02',
      description: '',
      baseCurrency: baseCurrency,
    ),
    members: const [],
    places: const [],
    schedules: const [],
    expenses: expenses,
    photos: const [],
    scheduleVotes: const [],
    shoppingItems: const [],
  );
}

Expense _expense({
  String title = '기타',
  double amountBase = 0,
  String paidBy = 'me',
  String splitType = 'equal',
  bool isDeposit = false,
  List<String> splitMembers = const [],
  String paymentType = 'personal',
  Map<String, double> splits = const {},
  Map<String, bool> settledSplits = const {},
  String? settlementStatus,
}) {
  return Expense(
    id: 'expense-$title-$amountBase',
    tripId: 'trip',
    title: title,
    totalAmount: amountBase,
    currency: 'KRW',
    fxRate: 1,
    amountBase: amountBase,
    paidBy: paidBy,
    createdBy: paidBy,
    visibility: ExpenseVisibility.trip,
    splitType: splitType,
    expenseDate: '2026-01-01',
    note: '',
    payerType: 'member',
    payMethod: 'cash',
    isDeposit: isDeposit,
    splitMembers: splitMembers,
    paymentType: paymentType,
    splits: splits,
    settledSplits: settledSplits,
    settlementStatus: settlementStatus,
  );
}

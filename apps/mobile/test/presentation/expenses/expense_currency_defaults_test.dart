import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';

void main() {
  test(
    'selected schedule stop wins, then first destination, never trip base',
    () {
      final defaults = deriveExpenseCurrencyDefaults(
        stops: [_stop('tokyo', 'JP', 0), _stop('paris', 'FR', 1)],
        countries: const [
          CountryOption(iso2: 'JP', nameEn: 'Japan', defaultCurrency: 'JPY'),
          CountryOption(iso2: 'FR', nameEn: 'France', defaultCurrency: 'EUR'),
        ],
      );

      expect(defaults.resolve(stopId: 'paris', fallbackCurrency: 'KRW'), 'EUR');
      expect(
        defaults.resolve(stopId: 'unknown', fallbackCurrency: 'KRW'),
        'JPY',
      );
    },
  );

  test('trip base is used only when no destination currency is available', () {
    final defaults = deriveExpenseCurrencyDefaults(
      stops: [_stop('unknown', 'ZZ', 0)],
      countries: const [],
    );

    expect(defaults.resolve(fallbackCurrency: 'USD'), 'USD');
  });

  test('same-symbol original currencies remain distinguishable by code', () {
    expect(CurrencyUtil.formatAmountWithCode(1000, 'JPY'), 'JPY 1,000');
    expect(CurrencyUtil.formatAmountWithCode(1000, 'CNY'), 'CNY 1,000.00');
  });

  for (final (currency, major, minor, exponent, expected) in [
    ('JPY', 3000.0, 3000, 0, 'JPY 3,000'),
    ('USD', 1234.5, 123450, 2, 'USD 1,234.50'),
    ('KWD', 1234.567, 1234567, 3, 'KWD 1,234.567'),
    ('CLF', -1234.0005, -12340005, 4, 'CLF -1,234.0005'),
  ]) {
    test('$currency 원장과 이전 지출에서 같은 원금을 표시한다', () {
      expect(
        formatMinorAmount(BigInt.from(minor), currency, exponent),
        expected,
      );
      expect(CurrencyUtil.formatAmountWithCode(major, currency), expected);
    });
  }

  test('카탈로그 단위로 반올림하고 소수와 부호를 그대로 보인다', () {
    expect(
      CurrencyUtil.formatAmountWithCode(-1.2345, 'ABC', exponent: 3),
      'ABC -1.235',
    );
    expect(
      CurrencyUtil.formatAmountWithCode(1.005, 'USD', exponent: 2),
      'USD 1.01',
    );
    expect(
      formatMinorAmount(BigInt.parse('9007199254740993'), 'KWD', 3),
      'KWD 9,007,199,254,740.993',
    );
    expect(
      CurrencyUtil.formatAmountWithCode(double.nan, 'JPY'),
      'JPY 환산 정보 없음',
    );
  });

  test('원금은 원장 유무와 관계없이 같고 큰 원 단위도 끝자리까지 보인다', () {
    final legacy = CurrencyUtil.formatAmountWithCode(45000, 'KRW');
    expect(legacy, formatMinorAmount(BigInt.from(45000), 'KRW', 0));
    expect(CurrencyUtil.formatAmountWithCode(1.3, 'KRW'), 'KRW 2');
    expect(
      formatMinorAmount(BigInt.parse('-9007199254740993'), 'KRW', 0),
      'KRW -9,007,199,254,740,993',
    );
    expect(formatMinorAmount(BigInt.one, 'KWD', 3), 'KWD 0.001');
  });

  test('minor boundary conversion preserves fractional originals', () {
    final display = ApproximateCurrencyDisplay.resolve(
      originalAmountMinor: BigInt.one,
      originalExponent: 3,
      originalCurrency: 'KWD',
      displayCurrency: 'KRW',
      ratesBaseCurrency: 'KRW',
      rates: const {'KWD': 0.0005},
    );

    expect(display.amount, 2);
    expect(display.label, '약 ₩2');
  });

  test('USD-profile rates cross-convert CNY to KRW', () {
    final display = ApproximateCurrencyDisplay.fromMajor(
      originalAmount: 100,
      originalCurrency: 'CNY',
      displayCurrency: 'KRW',
      ratesBaseCurrency: 'USD',
      rates: const {'USD': 1, 'KRW': 1350, 'CNY': 7.2},
    );

    expect(display.amount, closeTo(18750, 0.0001));
    expect(display.label, '약 ₩18,750');
  });

  test('missing FX is explicit and never treated as rate 1', () {
    final display = ApproximateCurrencyDisplay.resolve(
      originalAmountMinor: BigInt.from(1500),
      originalExponent: 2,
      originalCurrency: 'USD',
      displayCurrency: 'KRW',
      ratesBaseCurrency: 'KRW',
      rates: const {},
    );

    expect(display.amount, isNull);
    expect(display.label, 'KRW 환산 정보 없음');
  });
}

TripStop _stop(String id, String country, int position) => TripStop(
  id: id,
  tripId: 'trip',
  destinationId: 'destination-$id',
  position: position,
  localStartDate: null,
  localEndDate: null,
  timezone: null,
  visitKind: 'stay',
  createdBy: 'user',
  createdAt: '2026-09-12T00:00:00Z',
  updatedAt: '2026-09-12T00:00:00Z',
  destination: DestinationIdentity(
    id: 'destination-$id',
    scope: 'city',
    cityId: id,
    countryIso2: country,
    admin1Code: null,
    admin1Name: null,
    cityName: id,
    latitude: null,
    longitude: null,
    timezone: null,
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'user',
    confirmedAt: '2026-09-12T00:00:00Z',
  ),
);

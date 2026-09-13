import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/country_name.dart';

void main() {
  test('every curated country code has a Korean display name', () {
    final rows = File(
      '../../supabase/data/curated/country-currencies-final.csv',
    ).readAsLinesSync().skip(1);
    final codes = rows.map((row) => row.substring(0, 2)).toSet();

    expect(codes, hasLength(87));
    expect(countryNamesKo.keys.toSet(), codes);
    expect(codes.every((code) => koreanCountryName(code) != code), isTrue);
  });

  test('territory display names use the requested Korean spellings', () {
    expect(koreanCountryName('AX'), '올란드 제도');
    expect(koreanCountryName('GU'), '괌');
    expect(koreanCountryName('MP'), '북마리아나 제도');
    expect(koreanCountryName('HK'), '홍콩');
    expect(koreanCountryName('MO'), '마카오');
    expect(koreanCountryName('TW'), '대만');
  });

  test('unknown country code is preserved in normalized form', () {
    expect(koreanCountryName('xx'), 'XX');
  });
}

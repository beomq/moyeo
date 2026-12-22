import 'dart:io';

import 'package:moyeo/data/models/global_destination.dart';

import 'fake_global_trip_gateway.dart';

/// The picker only requests these two featured lists in the visual journeys.
class PickerCatalog extends FakeGlobalTripGateway {
  final _countries = <CountryOption>[];
  @override
  List<CountryOption> get countries => _countries;

  PickerCatalog() {
    citiesByCountry.clear();
    featuredByCountry.clear();
    for (final row in _rows('country-currencies')) {
      countries.add(
        CountryOption(iso2: row[0], nameEn: row[1], defaultCurrency: row[2]),
      );
    }
    for (final row in _rows('destinations')) {
      (citiesByCountry[row[1]] ??= []).add(
        CatalogCity(
          cityId: row[0],
          countryIso2: row[1],
          name: row[2],
          nameAscii: row[3],
          entityType: row[5],
          latitude: double.parse(row[8]),
          longitude: double.parse(row[9]),
          timezone: row[10],
          defaultCurrency: row[12],
          admin1Code: null,
          admin1Name: null,
          population: 0,
          personalVisitCount: 0,
          nextAfterPopulation: 0,
          nextAfterCityId: row[0],
        ),
      );
    }
    for (final entry
        in const {
          'KR': '서울 부산 제주시 강릉시 경주시 전주시 여수시 인천',
          'JP': '도쿄 오사카 교토 후쿠오카 삿포로 나하 나고야 요코하마',
        }.entries) {
      featuredByCountry[entry.key] = [
        for (final name in entry.value.split(' ')) byName(entry.key, name),
      ];
    }
  }

  CatalogCity byName(String iso, String name) =>
      citiesByCountry[iso]!.singleWhere((c) => c.name == name);

  Iterable<List<String>> _rows(String file) {
    final lines =
        File('../../supabase/data/curated/$file-final.csv').readAsLinesSync();
    final field = RegExp(r'(?:^|,)(?:"((?:[^"]|"")*)"|([^,]*))');
    return lines
        .skip(1)
        .map(
          (line) => [
            for (final m in field.allMatches(line))
              (m[1] ?? m[2]!).replaceAll('""', '"'),
          ],
        );
  }
}

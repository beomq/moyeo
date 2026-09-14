import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/global_destination.dart';

void main() {
  test('curated metadata survives the catalog JSON boundary', () {
    final city = CatalogCity.fromJson({
      'city_id': 'curated-id',
      'country_iso2': 'JP',
      'admin1_code': null,
      'admin1_name': null,
      'name': '도쿄',
      'name_ascii': 'Tokyo',
      'latitude': 35.68,
      'longitude': 139.76,
      'timezone': 'Asia/Tokyo',
      'population': 0,
      'personal_visit_count': 0,
      'next_after_population': 0,
      'next_after_city_id': 'curated-id',
      'default_currency': 'JPY',
      'entity_type': 'city',
      'timezone_scope': 'representative_point',
    });
    expect(city.defaultCurrency, 'JPY');
    expect(city.entityType, 'city');
    expect(city.timezoneScope, 'representative_point');
  });
}

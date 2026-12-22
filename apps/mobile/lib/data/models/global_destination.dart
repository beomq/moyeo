import 'package:flutter/foundation.dart';
import 'package:moyeo/core/util/country_name.dart';

@immutable
final class DestinationPage {
  const DestinationPage({required this.rows, required this.next});

  final List<CatalogCity> rows;
  final List<Object?>? next;
}

extension DestinationCountries on List<CountryOption> {
  String? initialCountryIso2(String? lastSelected) {
    final available =
        map(
          (c) => c.iso2.toUpperCase(),
        ).where((iso) => RegExp(r'^[A-Z]{2}$').hasMatch(iso)).toSet();
    final last = lastSelected?.toUpperCase();
    if (available.contains(last)) return last;
    return available.contains('KR') ? 'KR' : available.firstOrNull;
  }

  ({String? countryIso2, String? query}) destinationSearch(String input) {
    final words = input.trim().split(RegExp(r'\s+'));
    for (var end = words.length; end > 0; end--) {
      final prefix = words.take(end).join(' ').toLowerCase();
      for (final country in this) {
        if (country.iso2.toLowerCase() == prefix ||
            country.nameEn.toLowerCase() == prefix ||
            country.displayName.toLowerCase() == prefix ||
            (country.iso2 == 'KR' && prefix == '한국')) {
          return (
            countryIso2: country.iso2,
            query: end == words.length ? null : words.skip(end).join(' '),
          );
        }
      }
    }
    return (countryIso2: null, query: input.trim());
  }
}

@immutable
final class CountryOption {
  const CountryOption({
    required this.iso2,
    required this.nameEn,
    required this.defaultCurrency,
  });

  factory CountryOption.fromJson(Map<String, dynamic> json) => CountryOption(
    iso2: _requiredString(json, 'iso2'),
    nameEn: _requiredString(json, 'name_en'),
    defaultCurrency: _nullableString(json, 'default_currency'),
  );

  final String iso2;
  final String nameEn;
  final String? defaultCurrency;

  String get displayName => countryNamesKo[iso2.toUpperCase()] ?? nameEn;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CountryOption &&
          iso2 == other.iso2 &&
          nameEn == other.nameEn &&
          defaultCurrency == other.defaultCurrency;

  @override
  int get hashCode => Object.hash(iso2, nameEn, defaultCurrency);
}

@immutable
final class CatalogCity {
  const CatalogCity({
    required this.cityId,
    required this.countryIso2,
    required this.admin1Code,
    required this.admin1Name,
    required this.name,
    required this.nameAscii,
    required this.latitude,
    required this.longitude,
    required this.timezone,
    required this.population,
    required this.personalVisitCount,
    required this.nextAfterPopulation,
    required this.nextAfterCityId,
    this.defaultCurrency,
    this.entityType,
    this.timezoneScope,
  });

  factory CatalogCity.fromJson(Map<String, dynamic> json) => CatalogCity(
    cityId: _requiredString(json, 'city_id'),
    countryIso2: _requiredString(json, 'country_iso2'),
    admin1Code: _nullableString(json, 'admin1_code'),
    admin1Name: _nullableString(json, 'admin1_name'),
    name: _requiredString(json, 'name'),
    nameAscii: _requiredString(json, 'name_ascii'),
    latitude: _requiredDouble(json, 'latitude'),
    longitude: _requiredDouble(json, 'longitude'),
    timezone: _requiredString(json, 'timezone'),
    population: _requiredInt(json, 'population'),
    personalVisitCount: _requiredInt(json, 'personal_visit_count'),
    nextAfterPopulation: _requiredInt(json, 'next_after_population'),
    nextAfterCityId: _requiredString(json, 'next_after_city_id'),
    defaultCurrency: _nullableString(json, 'default_currency'),
    entityType: _nullableString(json, 'entity_type'),
    timezoneScope: _nullableString(json, 'timezone_scope'),
  );

  final String cityId;
  final String countryIso2;
  final String? admin1Code;
  final String? admin1Name;
  final String name;
  final String nameAscii;
  final double latitude;
  final double longitude;
  final String timezone;
  final int population;
  final int personalVisitCount;
  final int nextAfterPopulation;
  final String nextAfterCityId;
  final String? defaultCurrency;
  final String? entityType;
  final String? timezoneScope;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogCity &&
          cityId == other.cityId &&
          countryIso2 == other.countryIso2 &&
          admin1Code == other.admin1Code &&
          admin1Name == other.admin1Name &&
          name == other.name &&
          nameAscii == other.nameAscii &&
          latitude == other.latitude &&
          longitude == other.longitude &&
          timezone == other.timezone &&
          population == other.population &&
          personalVisitCount == other.personalVisitCount &&
          nextAfterPopulation == other.nextAfterPopulation &&
          nextAfterCityId == other.nextAfterCityId &&
          defaultCurrency == other.defaultCurrency &&
          entityType == other.entityType &&
          timezoneScope == other.timezoneScope;

  @override
  int get hashCode => Object.hash(
    cityId,
    countryIso2,
    admin1Code,
    admin1Name,
    name,
    nameAscii,
    latitude,
    longitude,
    timezone,
    population,
    personalVisitCount,
    nextAfterPopulation,
    nextAfterCityId,
    defaultCurrency,
    entityType,
    timezoneScope,
  );
}

@immutable
final class DestinationIdentity {
  const DestinationIdentity({
    required this.id,
    required this.scope,
    required this.cityId,
    required this.countryIso2,
    required this.admin1Code,
    required this.admin1Name,
    required this.cityName,
    required this.latitude,
    required this.longitude,
    required this.timezone,
    required this.resolutionSource,
    required this.providerPlaceId,
    required this.rawLabel,
    required this.confirmedBy,
    required this.confirmedAt,
  });

  factory DestinationIdentity.fromJson(Map<String, dynamic> json) =>
      DestinationIdentity(
        id: _requiredString(json, 'id'),
        scope: _requiredString(json, 'scope'),
        cityId: _nullableString(json, 'city_id'),
        countryIso2: _requiredString(json, 'country_iso2'),
        admin1Code: _nullableString(json, 'admin1_code'),
        admin1Name: _nullableString(json, 'admin1_name'),
        cityName: _nullableString(json, 'city_name'),
        latitude: _nullableDouble(json, 'latitude'),
        longitude: _nullableDouble(json, 'longitude'),
        timezone: _nullableString(json, 'timezone'),
        resolutionSource: _requiredString(json, 'resolution_source'),
        providerPlaceId: _nullableString(json, 'provider_place_id'),
        rawLabel: _nullableString(json, 'raw_label'),
        confirmedBy: _nullableString(json, 'confirmed_by'),
        confirmedAt: _requiredString(json, 'confirmed_at'),
      );

  final String id;
  final String scope;
  final String? cityId;
  final String countryIso2;
  final String? admin1Code;
  final String? admin1Name;
  final String? cityName;
  final double? latitude;
  final double? longitude;
  final String? timezone;
  final String resolutionSource;
  final String? providerPlaceId;
  final String? rawLabel;
  final String? confirmedBy;
  final String confirmedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DestinationIdentity &&
          id == other.id &&
          scope == other.scope &&
          cityId == other.cityId &&
          countryIso2 == other.countryIso2 &&
          admin1Code == other.admin1Code &&
          admin1Name == other.admin1Name &&
          cityName == other.cityName &&
          latitude == other.latitude &&
          longitude == other.longitude &&
          timezone == other.timezone &&
          resolutionSource == other.resolutionSource &&
          providerPlaceId == other.providerPlaceId &&
          rawLabel == other.rawLabel &&
          confirmedBy == other.confirmedBy &&
          confirmedAt == other.confirmedAt;

  @override
  int get hashCode => Object.hash(
    id,
    scope,
    cityId,
    countryIso2,
    admin1Code,
    admin1Name,
    cityName,
    latitude,
    longitude,
    timezone,
    resolutionSource,
    providerPlaceId,
    rawLabel,
    confirmedBy,
    confirmedAt,
  );
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('$key must be a string');
}

String? _nullableString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('$key must be a string or null');
}

double _requiredDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is num) return value.toDouble();
  throw FormatException('$key must be numeric');
}

double? _nullableDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is num) return value.toDouble();
  throw FormatException('$key must be numeric or null');
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw FormatException('$key must be an integer');
}

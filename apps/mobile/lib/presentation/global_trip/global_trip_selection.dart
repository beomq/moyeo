import 'package:flutter/foundation.dart';
import 'package:moyeo/data/models/global_destination.dart';

typedef DestinationSelectionIdentity =
    ({String countryIso2, String? cityId, String? rawLabel});

/// A destination chosen by [GlobalCityPickerScreen].
///
/// [cityId] also covers saved history without a live [city] catalog row.
/// The order of the returned list is the user's selection order.
@immutable
class GlobalDestinationSelection {
  factory GlobalDestinationSelection.catalog(CatalogCity city) =>
      GlobalDestinationSelection._(
        countryIso2: city.countryIso2,
        countryName: city.countryIso2,
        city: city,
        rawLabel: null,
        timezone:
            city.timezoneScope == 'representative_point' ? null : city.timezone,
        defaultCurrency: city.defaultCurrency,
      );

  const GlobalDestinationSelection.snapshot({
    required this.countryIso2,
    required this.countryName,
    required String cityId,
    required String? cityName,
    required this.timezone,
    this.defaultCurrency,
  }) : _snapshot = (id: cityId, name: cityName),
       city = null,
       rawLabel = null;

  const GlobalDestinationSelection.countryOnly({
    required this.countryIso2,
    required this.countryName,
    this.timezone,
    this.defaultCurrency,
  }) : _snapshot = null,
       city = null,
       rawLabel = null;

  const GlobalDestinationSelection.unresolved({
    required this.countryIso2,
    required this.countryName,
    required this.rawLabel,
    this.timezone,
    this.defaultCurrency,
  }) : _snapshot = null,
       city = null;

  final String countryIso2;
  final String countryName;
  final CatalogCity? city;
  final String? rawLabel;
  final String? timezone;
  final String? defaultCurrency;

  final ({String id, String? name})? _snapshot;
  String? get cityId => city?.cityId ?? _snapshot?.id;
  String? get cityName => city?.name ?? _snapshot?.name;
  bool get isCatalogCity => cityId != null;
  bool get isCountryOnly => cityId == null && rawLabel == null;
  bool get isUnresolved => rawLabel != null;

  DestinationSelectionIdentity get identity => (
    countryIso2: countryIso2,
    cityId: cityId,
    rawLabel: rawLabel,
  );

  bool matchesCity(CatalogCity candidate) =>
      countryIso2 == candidate.countryIso2 && cityId == candidate.cityId;

  // Trip dates and existing callers use the catalog UUID verbatim. Neither
  // non-catalog namespace can be a UUID, even when the label itself is one.
  String get key =>
      cityId ??
      (isCountryOnly ? 'country:$countryIso2' : 'raw:$countryIso2:$rawLabel');
  String get displayName => cityName ?? rawLabel ?? countryName;

  GlobalDestinationSelection withCountryName(String value) =>
      GlobalDestinationSelection._(
        countryIso2: countryIso2,
        countryName: value,
        city: city,
        snapshot: _snapshot,
        rawLabel: rawLabel,
        timezone: timezone,
        defaultCurrency: defaultCurrency,
      );

  const GlobalDestinationSelection._({
    ({String id, String? name})? snapshot,
    required this.countryIso2,
    required this.countryName,
    required this.city,
    required this.rawLabel,
    required this.timezone,
    required this.defaultCurrency,
  }) : _snapshot = snapshot;

  @override
  bool operator ==(Object other) =>
      other is GlobalDestinationSelection && other.identity == identity;

  @override
  int get hashCode => identity.hashCode;
}

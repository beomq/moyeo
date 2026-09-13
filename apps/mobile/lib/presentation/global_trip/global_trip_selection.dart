import 'package:flutter/foundation.dart';
import 'package:moyeo/data/models/global_destination.dart';

/// A destination chosen by [GlobalCityPickerScreen].
///
/// [city] is null for country-only and manually entered unresolved destinations.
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

  const GlobalDestinationSelection.countryOnly({
    required this.countryIso2,
    required this.countryName,
    this.defaultCurrency,
  }) : city = null,
       rawLabel = null,
       timezone = null;

  const GlobalDestinationSelection.unresolved({
    required this.countryIso2,
    required this.countryName,
    required this.rawLabel,
    this.timezone,
    this.defaultCurrency,
  }) : city = null;

  final String countryIso2;
  final String countryName;
  final CatalogCity? city;
  final String? rawLabel;
  final String? timezone;
  final String? defaultCurrency;

  bool get isCatalogCity => city != null;
  bool get isCountryOnly => city == null && rawLabel == null;
  bool get isUnresolved => rawLabel != null;

  String get key => city?.cityId ?? '$countryIso2:${rawLabel ?? '#country'}';
  String get displayName => city?.name ?? rawLabel ?? countryName;

  GlobalDestinationSelection withCountryName(String value) =>
      GlobalDestinationSelection._(
        countryIso2: countryIso2,
        countryName: value,
        city: city,
        rawLabel: rawLabel,
        timezone: timezone,
        defaultCurrency: defaultCurrency,
      );

  const GlobalDestinationSelection._({
    required this.countryIso2,
    required this.countryName,
    required this.city,
    required this.rawLabel,
    required this.timezone,
    required this.defaultCurrency,
  });

  @override
  bool operator ==(Object other) =>
      other is GlobalDestinationSelection && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

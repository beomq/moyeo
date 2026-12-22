part of 'global_city_picker_controller.dart';

List<CountryOption> orderedCountries(List<CountryOption> rows) {
  const shortcuts = ['KR', 'JP', 'VN', 'TH', 'TW', 'US'];
  final byIso = {
    for (final c in rows)
      if (RegExp(r'^[A-Z]{2}$').hasMatch(c.iso2)) c.iso2: c,
  };
  return [
    for (final code in shortcuts)
      if (byIso.remove(code) case final country?) country,
    ...(byIso.values.toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName))),
  ];
}

class GlobalCityPickerState {
  const GlobalCityPickerState({
    this.countries = const [],
    this.activeCountryIso2,
    this.cities = const [],
    this.selections = const [],
    this.query = '',
    this.submittedQuery = '',
    this.committed,
    this.globalResults = false,
    this.searching = false,
    this.loadingCountries = true,
    this.loadingCities = false,
    this.loadingMore = false,
    this.hasMore = false,
    this.error,
  });

  final List<CountryOption> countries;
  final String? activeCountryIso2;
  final List<CatalogCity> cities;
  final List<GlobalDestinationSelection> selections;
  final String query;
  final String submittedQuery;
  final String? committed;
  final bool globalResults;
  final bool searching;
  final bool loadingCountries;
  final bool loadingCities;
  final bool loadingMore;
  final bool hasMore;
  final String? error;

  CountryOption? get target =>
      globalResults || (searching && committed == null)
          ? null
          : countries.where((c) => c.iso2 == activeCountryIso2).firstOrNull;

  List<CountryOption> get matches {
    if (!globalResults) return const [];
    final term = submittedQuery.toLowerCase();
    return countries
        .where(
          (c) =>
              c.displayName.contains(term) ||
              c.nameEn.toLowerCase().contains(term) ||
              c.iso2.toLowerCase().contains(term),
        )
        .toList();
  }

  String countryDisplayName(String iso2) =>
      countries.where((c) => c.iso2 == iso2).firstOrNull?.displayName ?? iso2;

  GlobalCityPickerState copyWith({
    List<CatalogCity>? cities,
    List<GlobalDestinationSelection>? selections,
    String? query,
    bool? loadingCities,
    bool? loadingMore,
    bool? hasMore,
    String? error,
  }) {
    final pageChange = cities != null || error != null;
    return GlobalCityPickerState(
      countries: countries,
      activeCountryIso2: activeCountryIso2,
      cities: cities ?? this.cities,
      selections: selections ?? this.selections,
      query: query ?? this.query,
      submittedQuery: submittedQuery,
      committed: committed,
      globalResults: globalResults,
      searching: searching,
      loadingCountries: loadingCountries,
      loadingCities: loadingCities ?? (!pageChange && this.loadingCities),
      loadingMore: loadingMore ?? (!pageChange && this.loadingMore),
      hasMore: hasMore ?? (loadingCities != true && this.hasMore),
      error: pageChange ? error : this.error,
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

class GlobalCityPickerState {
  const GlobalCityPickerState({
    this.countries = const [],
    this.activeCountryIso2,
    this.cities = const [],
    this.selections = const [],
    this.query = '',
    this.submittedQuery = '',
    this.globalResults = false,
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
  final bool globalResults;
  final bool loadingCountries;
  final bool loadingCities;
  final bool loadingMore;
  final bool hasMore;
  final String? error;

  GlobalCityPickerState copyWith({
    List<CountryOption>? countries,
    String? activeCountryIso2,
    List<CatalogCity>? cities,
    List<GlobalDestinationSelection>? selections,
    String? query,
    String? submittedQuery,
    bool? globalResults,
    bool? loadingCountries,
    bool? loadingCities,
    bool? loadingMore,
    bool? hasMore,
    String? error,
    bool clearError = false,
  }) => GlobalCityPickerState(
    countries: countries ?? this.countries,
    activeCountryIso2: activeCountryIso2 ?? this.activeCountryIso2,
    cities: cities ?? this.cities,
    selections: selections ?? this.selections,
    query: query ?? this.query,
    submittedQuery: submittedQuery ?? this.submittedQuery,
    globalResults: globalResults ?? this.globalResults,
    loadingCountries: loadingCountries ?? this.loadingCountries,
    loadingCities: loadingCities ?? this.loadingCities,
    loadingMore: loadingMore ?? this.loadingMore,
    hasMore: hasMore ?? this.hasMore,
    error: clearError ? null : error ?? this.error,
  );

  String countryDisplayName(String iso2) =>
      countries
          .where((country) => country.iso2.toUpperCase() == iso2.toUpperCase())
          .map((country) => country.displayName)
          .firstOrNull ??
      iso2;
}

class GlobalCityPickerController
    extends AutoDisposeNotifier<GlobalCityPickerState> {
  late GlobalTripGateway _gateway;
  int _request = 0;
  var _active = true;

  @override
  GlobalCityPickerState build() {
    ref.watch(currentWorkspaceViewerProvider);
    _gateway = ref.watch(globalTripGatewayProvider);
    _request++;
    _active = true;
    ref.onDispose(() {
      _active = false;
      _request++;
    });
    return const GlobalCityPickerState();
  }

  bool _isCurrent(int request) => _active && request == _request;

  Future<void> initialize(List<GlobalDestinationSelection> initial) async {
    final request = ++_request;
    state = GlobalCityPickerState(selections: List.of(initial));
    final result = await _gateway.listCountries();
    if (!_isCurrent(request)) return;
    await result.when(
      success: (countries) async {
        if (countries.isEmpty) {
          state = state.copyWith(
            loadingCountries: false,
            error: '등록된 국가가 없습니다.',
          );
          return;
        }
        final sortedCountries = List<CountryOption>.of(countries)
          ..sort((a, b) => a.displayName.compareTo(b.displayName));
        state = state.copyWith(
          countries: sortedCountries,
          activeCountryIso2: sortedCountries.first.iso2,
          loadingCountries: false,
          clearError: true,
        );
        await loadCities();
      },
      failure: (error) async {
        state = state.copyWith(loadingCountries: false, error: _message(error));
      },
    );
  }

  Future<void> selectCountry(String iso2) async {
    state = state.copyWith(
      activeCountryIso2: iso2,
      cities: const [],
      query: '',
      submittedQuery: '',
      globalResults: false,
    );
    await loadCities();
  }

  void setQuery(String value) => state = state.copyWith(query: value);

  Future<void> search() async {
    if (state.activeCountryIso2 == null) return;
    final query = state.query.trim();
    final matchingCountry =
        query.isEmpty
            ? null
            : state.countries
                .where((country) => _matchesCountry(country, query))
                .firstOrNull;
    state = state.copyWith(
      activeCountryIso2: matchingCountry?.iso2 ?? state.activeCountryIso2,
      submittedQuery: matchingCountry == null ? query : '',
      globalResults: query.isNotEmpty && matchingCountry == null,
    );
    await loadCities();
  }

  Future<void> loadCities() async {
    final globalResults = state.globalResults;
    final country = globalResults ? null : state.activeCountryIso2;
    final submittedQuery = state.submittedQuery;
    if (!globalResults && country == null) return;
    final request = ++_request;
    state = state.copyWith(
      loadingCities: true,
      cities: const [],
      clearError: true,
    );
    final result = await _gateway.browseCities(
      countryIso2: country,
      query: globalResults ? submittedQuery : null,
      limit: 30,
    );
    if (!_isCurrent(request)) return;
    result.when(
      success:
          (cities) =>
              state = state.copyWith(
                cities: cities,
                loadingCities: false,
                hasMore: cities.length == 30,
                clearError: true,
              ),
      failure:
          (error) =>
              state = state.copyWith(
                loadingCities: false,
                error: _message(error),
              ),
    );
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.loadingMore || state.cities.isEmpty) return;
    final globalResults = state.globalResults;
    final country = globalResults ? null : state.activeCountryIso2;
    final submittedQuery = state.submittedQuery;
    if (!globalResults && country == null) return;
    final tail = state.cities.last;
    final request = ++_request;
    state = state.copyWith(loadingMore: true, clearError: true);
    final result = await _gateway.browseCities(
      countryIso2: country,
      query: globalResults ? submittedQuery : null,
      afterPopulation: tail.nextAfterPopulation,
      afterCityId: tail.nextAfterCityId,
      limit: 30,
    );
    if (!_isCurrent(request)) return;
    result.when(
      success:
          (cities) =>
              state = state.copyWith(
                cities: [...state.cities, ...cities],
                loadingMore: false,
                hasMore: cities.length == 30,
              ),
      failure:
          (error) =>
              state = state.copyWith(
                loadingMore: false,
                error: _message(error),
              ),
    );
  }

  void toggleCity(CatalogCity city, {required bool allowMultiple}) {
    final existing = state.selections.indexWhere(
      (item) => item.key == city.cityId,
    );
    if (existing >= 0) {
      final next = List<GlobalDestinationSelection>.of(state.selections)
        ..removeAt(existing);
      state = state.copyWith(selections: next);
      return;
    }
    final countryName =
        state.countries
            .where((country) => country.iso2 == city.countryIso2)
            .map((country) => country.displayName)
            .firstOrNull ??
        city.countryIso2;
    final selection = GlobalDestinationSelection.catalog(
      city,
    ).withCountryName(countryName);
    state = state.copyWith(
      selections:
          allowMultiple ? [...state.selections, selection] : [selection],
    );
  }

  void addCountryOnly({required bool allowMultiple}) {
    final country = _activeCountry;
    if (country == null) return;
    _append(
      GlobalDestinationSelection.countryOnly(
        countryIso2: country.iso2,
        countryName: country.displayName,
        defaultCurrency: country.defaultCurrency,
      ),
      allowMultiple,
    );
  }

  void addUnresolved(
    String label,
    String? timezone, {
    required bool allowMultiple,
  }) {
    final country = _activeCountry;
    final value = label.trim();
    if (country == null || value.isEmpty) return;
    _append(
      GlobalDestinationSelection.unresolved(
        countryIso2: country.iso2,
        countryName: country.displayName,
        rawLabel: value,
        timezone: timezone?.trim().isEmpty == true ? null : timezone?.trim(),
        defaultCurrency: country.defaultCurrency,
      ),
      allowMultiple,
    );
  }

  void remove(String key) =>
      state = state.copyWith(
        selections: state.selections.where((item) => item.key != key).toList(),
      );

  CountryOption? get _activeCountry =>
      state.countries
          .where((country) => country.iso2 == state.activeCountryIso2)
          .firstOrNull;

  void _append(GlobalDestinationSelection selection, bool allowMultiple) {
    final withoutDuplicate =
        state.selections.where((item) => item.key != selection.key).toList();
    state = state.copyWith(
      selections:
          allowMultiple ? [...withoutDuplicate, selection] : [selection],
    );
  }
}

bool _matchesCountry(CountryOption country, String query) {
  final normalized = query.toLowerCase();
  return country.iso2.toLowerCase() == normalized ||
      country.nameEn.trim().toLowerCase() == normalized ||
      country.displayName.trim().toLowerCase() == normalized;
}

String _message(Exception error) =>
    error.toString().replaceFirst('Exception: ', '');

final globalCityPickerControllerProvider = AutoDisposeNotifierProvider<
  GlobalCityPickerController,
  GlobalCityPickerState
>(GlobalCityPickerController.new);

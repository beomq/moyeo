import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

part 'global_city_picker_state.dart';

final globalCityPickerControllerProvider = AutoDisposeNotifierProvider<
  GlobalCityPickerController,
  GlobalCityPickerState
>(GlobalCityPickerController.new);

class GlobalCityPickerController
    extends AutoDisposeNotifier<GlobalCityPickerState> {
  late GlobalTripGateway _gateway;
  int _request = 0;
  var _active = true;
  final _cursors = <List<Object?>>[];
  String? _browseCountry;
  String? _filter;

  @override
  GlobalCityPickerState build() {
    ref.watch(currentWorkspaceViewerProvider);
    _gateway = ref.watch(globalTripGatewayProvider);
    _request++;
    _active = true;
    _browseCountry = _filter = null;
    _cursors.clear();
    ref.onDispose(() {
      _active = false;
      _request++;
    });
    return const GlobalCityPickerState();
  }

  bool _isCurrent(int request) => _active && request == _request;

  Future<void> initialize(List<GlobalDestinationSelection> initial) async {
    final request = ++_request;
    _filter = null;
    state = GlobalCityPickerState(selections: List.unmodifiable(initial));
    final result = await _gateway.listCountries();
    if (!_isCurrent(request)) return;
    final countries = result.when(
      success: (rows) => orderedCountries(rows),
      failure: (_) => const <CountryOption>[],
    );
    final iso = countries.initialCountryIso2(initial.lastOrNull?.countryIso2);
    if (iso == null) {
      state = GlobalCityPickerState(
        loadingCountries: false,
        selections: state.selections,
        error: '국가 목록을 불러오지 못했어요.',
      );
      return;
    }
    _browseCountry = iso;
    state = GlobalCityPickerState(
      countries: countries,
      activeCountryIso2: iso,
      loadingCountries: false,
      selections: state.selections,
    );
    await loadCities();
  }

  Future<void> selectCountry(String iso2) async {
    if (!state.countries.any((c) => c.iso2 == iso2)) return;
    _browseCountry = iso2;
    _filter = null;
    setQuery('');
    await search(force: true);
  }

  void setQuery(String value) => state = state.copyWith(query: value);

  // Invalidate the previous results as soon as editing starts, even while
  // an IME is composing. A draft alone must never drive pagination.
  void editing(String value) {
    _request++;
    _cursors.clear();
    state = GlobalCityPickerState(
      countries: state.countries,
      selections: state.selections,
      activeCountryIso2: _browseCountry,
      loadingCountries: false,
      loadingCities: true,
      query: value,
      searching: true,
    );
  }

  Future<void> search({bool force = false, String? filter}) async {
    if (_browseCountry == null) return;
    final text = state.query.trim();
    if (!force && state.committed == text && state.error == null) return;
    if (text.isEmpty || force) _filter = filter;
    if (text.runes.length > 100) {
      _request++;
      state = GlobalCityPickerState(
        countries: state.countries,
        selections: state.selections,
        activeCountryIso2: _browseCountry,
        loadingCountries: false,
        query: text,
        searching: true,
        error: '검색어는 100자 이내로 입력해 주세요.',
      );
      return;
    }
    final parsed = state.countries.destinationSearch(text);
    final scope = parsed.countryIso2 ?? _filter;
    final term = parsed.query ?? '';
    state = GlobalCityPickerState(
      countries: state.countries,
      selections: state.selections,
      loadingCountries: false,
      query: state.query,
      committed: text,
      submittedQuery: term,
      searching: text.isNotEmpty,
      globalResults: text.isNotEmpty && scope == null,
      activeCountryIso2: scope ?? _browseCountry,
    );
    await loadCities();
  }

  Future<void> loadCities() => _load(more: false);
  Future<void> loadMore() async {
    if (state.hasMore && !state.loadingMore) await _load(more: true);
  }

  Future<void> _load({required bool more}) async {
    final scope = state.globalResults ? null : state.activeCountryIso2;
    final term = state.submittedQuery;
    if (scope == null && term.isEmpty) return;
    final request = ++_request;
    if (!more) _cursors.clear();
    state = state.copyWith(
      cities: more ? state.cities : const [],
      loadingCities: !more,
      loadingMore: more,
    );
    final gateway = _gateway;
    if (gateway is! DestinationDiscoveryGateway) {
      state = state.copyWith(error: '여행지 검색을 사용할 수 없어요.');
      return;
    }
    final result = await gateway.discoverDestinations(
      countryIso2: scope,
      query: term.isEmpty ? null : term,
      cursor: more ? _cursors.last : null,
      limit: term.isEmpty ? 8 : 30,
    );
    if (!_isCurrent(request)) return;
    result.when(
      success: (page) {
        final next = page.next;
        final ids = state.cities.map((c) => c.cityId).toSet();
        if (page.rows.any(
              (row) =>
                  row.cityId.trim().isEmpty ||
                  !ids.add(row.cityId) ||
                  (scope != null && row.countryIso2 != scope),
            ) ||
            (term.isEmpty && (page.rows.length > 8 || next != null)) ||
            (next != null &&
                (page.rows.isEmpty ||
                    next.isEmpty ||
                    _cursors.any((seen) => listEquals(seen, next))))) {
          state = state.copyWith(
            hasMore: false,
            error: '목록이 변경됐어요. 처음부터 다시 검색해 주세요.',
          );
          return;
        }
        if (next != null) _cursors.add(List.unmodifiable(next));
        state = state.copyWith(
          cities: [...state.cities, ...page.rows],
          hasMore: next != null,
        );
      },
      failure: (_) {
        state = state.copyWith(
          error: more ? '다음 여행지를 불러오지 못했어요.' : '여행지를 불러오지 못했어요.',
        );
      },
    );
  }

  void toggleCity(CatalogCity city, {required bool allowMultiple}) {
    final index = state.selections.indexWhere((s) => s.matchesCity(city));
    if (index >= 0) {
      removeAt(index);
      return;
    }
    _append(
      GlobalDestinationSelection.catalog(
        city,
      ).withCountryName(state.countryDisplayName(city.countryIso2)),
      allowMultiple,
    );
  }

  void addCountryOnly({required bool allowMultiple}) {
    final country = state.target;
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
    final country = state.target;
    if (country == null || label.trim().isEmpty) return;
    _append(
      GlobalDestinationSelection.unresolved(
        countryIso2: country.iso2,
        countryName: country.displayName,
        rawLabel: label.trim(),
        timezone: timezone?.trim().isEmpty == true ? null : timezone?.trim(),
        defaultCurrency: country.defaultCurrency,
      ),
      allowMultiple,
    );
  }

  void remove(String key) {
    final index = state.selections.indexWhere((item) => item.key == key);
    if (index >= 0) removeAt(index);
  }

  void removeAt(int index) {
    state = state.copyWith(
      selections: List.of(state.selections)..removeAt(index),
    );
  }

  void _append(GlobalDestinationSelection selection, bool allowMultiple) {
    if (allowMultiple && state.selections.contains(selection)) return;
    state = state.copyWith(
      selections: [if (allowMultiple) ...state.selections, selection],
    );
  }
}

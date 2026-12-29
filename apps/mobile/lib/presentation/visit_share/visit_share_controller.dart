import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';
import 'package:moyeo/presentation/visit_share/visit_share_service.dart';

enum VisitShareScope { countriesOnly, countriesAndCities }

enum VisitShareRatio {
  portrait(4 / 5),
  square(1);

  const VisitShareRatio(this.value);
  final double value;
}

enum VisitShareLoadStatus { loading, ready, empty, error }

enum VisitShareActionStatus {
  idle,
  rendering,
  sharing,
  success,
  dismissed,
  unavailable,
  error,
}

@immutable
class VisitShareState {
  const VisitShareState({
    this.loadStatus = VisitShareLoadStatus.loading,
    this.actionStatus = VisitShareActionStatus.idle,
    this.scope = VisitShareScope.countriesOnly,
    this.ratio = VisitShareRatio.portrait,
    this.countryVisitCounts = const {},
    this.cityMarkers = const [],
    this.journeyCount = 0,
    this.includeMap = true,
    this.includeCountryCount = true,
    this.includeJourneyCount = true,
    this.includeServiceName = true,
    this.includeNickname = false,
    this.nickname,
    this.errorMessage,
  });

  final VisitShareLoadStatus loadStatus;
  final VisitShareActionStatus actionStatus;
  final VisitShareScope scope;
  final VisitShareRatio ratio;
  final Map<String, int> countryVisitCounts;
  final List<VisitMapMarker> cityMarkers;
  final int journeyCount;
  final bool includeMap;
  final bool includeCountryCount;
  final bool includeJourneyCount;
  final bool includeServiceName;
  final bool includeNickname;
  final String? nickname;
  final String? errorMessage;

  bool get showCities => scope == VisitShareScope.countriesAndCities;
  bool get showCityNames => showCities && cityMarkers.isNotEmpty;
  bool get showCounts => includeCountryCount || includeJourneyCount;
  bool get showCityCount => showCities && showCounts;

  int get countryCount => countryVisitCounts.length;
  int get cityCount => cityMarkers.length;
  bool get canShare =>
      loadStatus == VisitShareLoadStatus.ready &&
      actionStatus != VisitShareActionStatus.rendering &&
      actionStatus != VisitShareActionStatus.sharing;

  VisitShareState copyWith({
    VisitShareLoadStatus? loadStatus,
    VisitShareActionStatus? actionStatus,
    VisitShareScope? scope,
    VisitShareRatio? ratio,
    Map<String, int>? countryVisitCounts,
    List<VisitMapMarker>? cityMarkers,
    int? journeyCount,
    bool? includeMap,
    bool? includeCountryCount,
    bool? includeJourneyCount,
    bool? includeServiceName,
    bool? includeNickname,
    String? nickname,
    bool clearError = false,
    String? errorMessage,
  }) => VisitShareState(
    loadStatus: loadStatus ?? this.loadStatus,
    actionStatus: actionStatus ?? this.actionStatus,
    scope: scope ?? this.scope,
    ratio: ratio ?? this.ratio,
    countryVisitCounts: countryVisitCounts ?? this.countryVisitCounts,
    cityMarkers: cityMarkers ?? this.cityMarkers,
    journeyCount: journeyCount ?? this.journeyCount,
    includeMap: includeMap ?? this.includeMap,
    includeCountryCount: includeCountryCount ?? this.includeCountryCount,
    includeJourneyCount: includeJourneyCount ?? this.includeJourneyCount,
    includeServiceName: includeServiceName ?? this.includeServiceName,
    includeNickname: includeNickname ?? this.includeNickname,
    nickname: nickname ?? this.nickname,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
  );
}

final visitShareControllerProvider =
    AutoDisposeNotifierProvider<VisitShareController, VisitShareState>(
      VisitShareController.new,
    );

class VisitShareController extends AutoDisposeNotifier<VisitShareState> {
  var _initialized = false;
  var _request = 0;
  var _shareRevision = 0;
  var _active = true;
  Object? _accountKey;

  @override
  VisitShareState build() {
    _accountKey = ref.read(visitMapAccountKeyProvider);
    ref.listen<Object?>(visitMapAccountKeyProvider, (_, next) {
      if (!_active || next == _accountKey) return;
      _request++;
      _shareRevision++;
      _initialized = false;
      _accountKey = next;
      state = const VisitShareState();
      _loadIfUninitialized(next);
    });
    ref.onDispose(() {
      _active = false;
      _request++;
      _shareRevision++;
    });
    _loadIfUninitialized(_accountKey);
    return const VisitShareState();
  }

  void _loadIfUninitialized(Object? accountKey) {
    Future.microtask(() {
      if (_active && _accountKey == accountKey && !_initialized) {
        _initialized = true;
        load();
      }
    });
  }

  bool _isCurrent(int request, Object? accountKey) =>
      _active &&
      accountKey == ref.read(visitMapAccountKeyProvider) &&
      request == _request &&
      accountKey == _accountKey;

  bool _isShareCurrent(int revision, Object? accountKey) =>
      _active &&
      accountKey == ref.read(visitMapAccountKeyProvider) &&
      revision == _shareRevision &&
      accountKey == _accountKey;

  Future<void> initialize({
    PersonalVisitSummary? summary,
    List<PersonalVisitDestination>? destinations,
    String? nickname,
  }) async {
    if (!_active || _initialized) return;
    _initialized = true;
    state = state.copyWith(nickname: _cleanNickname(nickname));
    if (summary != null && destinations != null) {
      _setData(summary, destinations);
      return;
    }
    if (summary != null || destinations != null) {
      state = state.copyWith(
        loadStatus: VisitShareLoadStatus.error,
        errorMessage: '공유 정보를 불러오지 못했어요.',
      );
      return;
    }
    await load();
  }

  Future<void> load() async {
    if (!_active) return;
    _initialized = true;
    final request = ++_request;
    final accountKey = _accountKey;
    _shareRevision++;
    state = VisitShareState(nickname: state.nickname);
    final gateway = ref.read(visitMapGatewayProvider);
    final summaryFuture = gateway.getSummary();
    final destinationsFuture = ref.read(visitShareDestinationsProvider)();
    final summaryResult = await summaryFuture;
    final destinationsResult = await destinationsFuture;
    if (!_isCurrent(request, accountKey)) return;
    PersonalVisitSummary? summary;
    List<PersonalVisitDestination>? destinations;
    Exception? failure;
    summaryResult.when(
      success: (value) => summary = value,
      failure: (error) => failure = error,
    );
    destinationsResult.when(
      success: (value) => destinations = value,
      failure: (error) => failure ??= error,
    );
    if (failure != null || summary == null || destinations == null) {
      state = state.copyWith(
        loadStatus: VisitShareLoadStatus.error,
        errorMessage: '공유 정보를 불러오지 못했어요.',
      );
      return;
    }
    _setData(summary!, destinations!);
  }

  void _setData(
    PersonalVisitSummary summary,
    List<PersonalVisitDestination> destinations,
  ) {
    final counts = <String, int>{
      for (final country in summary.countries)
        if (country.visitCount > 0)
          country.countryIso2.toUpperCase(): country.visitCount,
    };
    final snapshots = <(String, String), PersonalVisitDestination>{};
    // The dedicated RPC evaluates journey periods (including undated
    // imports). Dated preview rows must also qualify *before* deduplication.
    final now = DateTime.now().toUtc();
    final today = DateTime(now.year, now.month, now.day);
    for (final item in destinations) {
      final countryIso2 = item.countryIso2.toUpperCase();
      if (item.visitKind == PersonalVisitKind.visited &&
          item.localEndDate?.isAfter(today) != true &&
          item.localStartDate?.isAfter(today) != true &&
          item.id.trim().isNotEmpty &&
          item.journeyId.trim().isNotEmpty &&
          counts.containsKey(countryIso2) &&
          item.cityId?.trim().isNotEmpty == true &&
          item.cityName?.trim().isNotEmpty == true &&
          item.latitude?.isFinite == true &&
          item.longitude?.isFinite == true &&
          item.latitude! >= -90 &&
          item.latitude! <= 90 &&
          item.longitude! >= -180 &&
          item.longitude! <= 180) {
        snapshots.putIfAbsent((countryIso2, item.cityId!), () => item);
      }
    }
    final markers = <VisitMapMarker>[];
    for (final city in summary.cities) {
      final countryIso2 = city.countryIso2.toUpperCase();
      if (city.visitCount <= 0 || !counts.containsKey(countryIso2)) {
        continue;
      }
      final snapshot = snapshots.remove((countryIso2, city.cityId));
      if (snapshot == null) continue;
      markers.add(
        VisitMapMarker(
          countryIso2: countryIso2,
          cityId: city.cityId,
          label: snapshot.cityName!.trim(),
          latitude: snapshot.latitude!,
          longitude: snapshot.longitude!,
          visitCount: city.visitCount,
        ),
      );
    }
    state = state.copyWith(
      loadStatus:
          counts.isEmpty
              ? VisitShareLoadStatus.empty
              : VisitShareLoadStatus.ready,
      actionStatus: VisitShareActionStatus.idle,
      countryVisitCounts: Map.unmodifiable(counts),
      cityMarkers: List.unmodifiable(markers),
      journeyCount: summary.journeyCount,
      clearError: true,
    );
  }

  void selectScope(VisitShareScope value) {
    if (!_active || value == state.scope) return;
    _cancelCapture();
    state = state.copyWith(scope: value, clearError: true);
  }

  void selectRatio(VisitShareRatio value) {
    if (!_active || value == state.ratio) return;
    _cancelCapture();
    state = state.copyWith(ratio: value, clearError: true);
  }

  void setIncludeMap(bool value) =>
      _setPrivacyOption(value != state.includeMap, () {
        state = state.copyWith(includeMap: value);
      });
  void setIncludeCountryCount(bool value) =>
      _setPrivacyOption(value != state.includeCountryCount, () {
        state = state.copyWith(includeCountryCount: value);
      });
  void setIncludeJourneyCount(bool value) =>
      _setPrivacyOption(value != state.includeJourneyCount, () {
        state = state.copyWith(includeJourneyCount: value);
      });
  void setIncludeServiceName(bool value) =>
      _setPrivacyOption(value != state.includeServiceName, () {
        state = state.copyWith(includeServiceName: value);
      });
  void setIncludeNickname(bool value) {
    final included = value && state.nickname != null;
    _setPrivacyOption(included != state.includeNickname, () {
      state = state.copyWith(includeNickname: included);
    });
  }

  void _setPrivacyOption(bool changed, void Function() update) {
    if (!_active || !changed) return;
    _cancelCapture();
    update();
  }

  void _cancelCapture() {
    _shareRevision++;
    state = state.copyWith(
      actionStatus: VisitShareActionStatus.idle,
      clearError: true,
    );
  }

  Future<VisitShareActionStatus?> renderAndShare(
    Future<Uint8List> Function() capture,
    Rect origin,
  ) async {
    if (!_active || !state.canShare) return null;
    final revision = ++_shareRevision;
    final accountKey = _accountKey;
    state = state.copyWith(
      actionStatus: VisitShareActionStatus.rendering,
      clearError: true,
    );

    Uint8List pngBytes;
    try {
      pngBytes = await capture();
    } catch (_) {
      if (!_isShareCurrent(revision, accountKey)) return null;
      state = state.copyWith(
        actionStatus: VisitShareActionStatus.error,
        errorMessage: '공유 이미지를 만들지 못했어요.',
      );
      return VisitShareActionStatus.error;
    }
    if (!_isShareCurrent(revision, accountKey)) return null;

    state = state.copyWith(actionStatus: VisitShareActionStatus.sharing);
    try {
      final result = await ref
          .read(visitShareServiceProvider)
          .sharePng(pngBytes: pngBytes, sharePositionOrigin: origin);
      if (!_isShareCurrent(revision, accountKey)) return null;
      final status = switch (result) {
        VisitNativeShareResult.success => VisitShareActionStatus.success,
        VisitNativeShareResult.dismissed => VisitShareActionStatus.dismissed,
        VisitNativeShareResult.unavailable =>
          VisitShareActionStatus.unavailable,
      };
      state = state.copyWith(actionStatus: status);
      return status;
    } catch (_) {
      if (!_isShareCurrent(revision, accountKey)) return null;
      state = state.copyWith(
        actionStatus: VisitShareActionStatus.error,
        errorMessage: '이미지를 공유하지 못했어요.',
      );
      return VisitShareActionStatus.error;
    }
  }
}

String? _cleanNickname(String? value) {
  final clean = value?.trim();
  return clean == null || clean.isEmpty ? null : clean;
}

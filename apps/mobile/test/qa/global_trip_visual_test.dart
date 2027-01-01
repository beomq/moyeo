import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/global_currency/widgets/currency_amount_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_base_currency_review_sheet.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_panel.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_summary_card.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';
import 'package:moyeo/presentation/global_itinerary/partial_attendance_controller.dart';
import 'package:moyeo/presentation/global_itinerary/screens/global_itinerary_screen.dart';
import 'package:moyeo/presentation/global_itinerary/screens/partial_attendance_screen.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/contextual_place_search_sheet.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/schedule_context_editor.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_controller.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_screen.dart';
import 'package:moyeo/presentation/personal_history/confirm_trip_visit_screen.dart';
import 'package:moyeo/presentation/personal_history/manual_visit_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/personal_history_screen.dart';
import 'package:moyeo/presentation/visit_map/country_visit_detail_screen.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';
import 'package:moyeo/presentation/visit_map/personal_visit_map_screen.dart';
import 'package:moyeo/presentation/visit_map/world_geometry_controller.dart';
import 'package:moyeo/presentation/visit_share/visit_share_controller.dart';
import 'package:moyeo/presentation/visit_share/visit_share_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../presentation/global_trip/picker_catalog.dart';
import '../support/flutter_sdk.dart';

const _captureKey = ValueKey('visual-capture-boundary');
final _records = <Map<String, Object?>>[];
late Directory _output;
late List<WorldCountryGeometry> _worldGeometry;

void main() {
  setUpAll(() async {
    await _loadFonts();
    final geometryResult = await WorldGeometryRepository().loadCountries();
    _worldGeometry = geometryResult.when(
      success: (countries) => countries,
      failure: (error) => throw error,
    );
    final configured = Platform.environment['GLOBAL_TRIP_VISUAL_DIR'];
    _output =
        configured == null || configured.trim().isEmpty
            ? Directory.systemTemp.createTempSync('moyeo-global-visual-')
            : Directory(configured);
    if (_output.existsSync() && _output.listSync().isNotEmpty) {
      throw StateError(
        'Visual output directory must be empty: ${_output.path}',
      );
    }
    _output.createSync(recursive: true);
  });

  tearDownAll(() {
    final manifest = {
      'schema': 1,
      'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'renderer':
          'Flutter widget test RenderRepaintBoundary.toImage(pixelRatio: 1)',
      'designReferences': [
        'apps/mobile/DESIGN.md section 10',
        '.omo/evidence/global-trip/city-selector-exports/s9lFM.png',
        '.omo/evidence/global-trip/component-repair-exports/*.png',
      ],
      'fontSources': [
        'assets/fonts/SUIT-{Regular,Medium,SemiBold,Bold}.ttf',
        robotoRegularFontPath,
        materialIconsFontPath,
      ],
      'sourceFreshness': {
        'worktree': Directory.current.path,
        'gitHead': _git(['rev-parse', 'HEAD']),
        'gitStatusSha256Input': _git(['status', '--short']),
        'capturedAfterEpochMs': DateTime.now().millisecondsSinceEpoch,
      },
      'captures': _records,
      'layoutExceptions': 0,
    };
    File(
      '${_output.path}/manifest.json',
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));
    debugPrint('[visual] packet ${_output.path} (${_records.length} captures)');
  });

  void register(
    _Surface surface,
    Size size,
    Brightness brightness, {
    required String state,
  }) {
    testWidgets(
      'visual ${surface.name} ${size.width.toInt()}x${size.height.toInt()} ${brightness.name}',
      (tester) => _capture(tester, surface, size, brightness, state: state),
    );
  }

  testWidgets('visual picker searches beyond majors without losing history', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(theme: lightTheme, home: _picker()));
    await _verifyPicker(tester);
    expect(find.text('요크'), findsNothing);
    await tester.enterText(find.byType(TextField), 'GB York');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    await tester.tap(find.text('요크'));
    await tester.pump();
    expect(find.text('선택한 도시 4곳 추가'), findsOneWidget);
    await tester.tap(find.byTooltip('검색어 지우기'));
    await tester.pumpAndSettle();
    expect(find.text('London'), findsOneWidget);
    expect(find.text('요크'), findsNothing);
    expect(find.text('요크 · GB ×'), findsOneWidget);
  });

  final standard = <_Surface>[
    _Surface('creation_populated', _creation, prepare: _prepareCreation),
    _Surface('picker_three_selected_history', _picker, prepare: _verifyPicker),
    _Surface('stop_editor_overlap_undated', _route),
    _Surface('overlap_itinerary', _itinerary),
    _Surface('scoped_search', _search, prepare: _prepareSearch),
    _Surface('wishlist_filters', _wishlist, prepare: _prepareWishlist),
    _Surface('wishlist_empty', _wishlist, prepare: _prepareWishlistEmpty),
    _Surface('wishlist_confirmation', _contextConfirm),
    _Surface('partial_attendance', _attendance),
    _Surface('currency_complete_conversion', _currencyComplete),
    _Surface('currency_missing_fx', _currencyMissing),
    _Surface(
      'base_currency_conversion_review',
      _baseCurrencyReview,
      overrides: _baseCurrencyOverrides,
      prepare: _openBaseCurrencyReview,
    ),
    _Surface('personal_world_map', _map, prepare: _verifyMap),
    _Surface('manual_history', _history),
    _Surface('trip_history_confirmation', _confirmHistory),
    _Surface('manual_history_entry', _manual),
    _Surface('manual_history_unknown', _manualUnknown),
    _Surface('manual_history_imported_readonly', _manualReadonly),
    _Surface('country_detail', _countryDetail, prepare: _verifyCountryDetail),
    _Surface('share_country_only_privacy', _share, overrides: _shareOverrides),
    _Surface(
      'share_country_city',
      _share,
      overrides: _shareOverrides,
      prepare: _prepareCityShare,
    ),
  ];
  for (final surface in standard) {
    for (final size in const [Size(390, 844), Size(768, 1024)]) {
      for (final brightness in Brightness.values) {
        register(surface, size, brightness, state: 'loaded');
      }
    }
  }

  for (final item in <(_Surface, Size)>[
    (_Surface('creation_dense', _creation), const Size(320, 844)),
    (
      _Surface('picker_dense', _picker, prepare: _verifyPicker),
      const Size(320, 844),
    ),
    (
      _Surface('stop_editor_dense', _route, prepare: _openStopEditor),
      const Size(320, 844),
    ),
    (_Surface('context_confirm_dense', _contextConfirm), const Size(320, 844)),
    (_Surface('attendance_dense', _attendance), const Size(320, 844)),
    (_Surface('attendance_wide_controls', _attendance), const Size(430, 844)),
    (
      _Surface('currency_wide_controls', _currencyMissing),
      const Size(430, 844),
    ),
    (
      _Surface('share_wide_controls', _share, overrides: _shareOverrides),
      const Size(430, 844),
    ),
    (_Surface('manual_form_dense', _manual), const Size(320, 844)),
  ]) {
    register(item.$1, item.$2, Brightness.light, state: 'stress');
  }

  for (final surface in <_Surface>[
    _Surface('creation_validation_error', _creation, prepare: _submitCreation),
    _Surface('route_empty', _routeEmpty),
    _Surface('route_readonly', _routeReadonly),
    _Surface('route_retryable_error', _routeError),
    _Surface('itinerary_loading', _itineraryLoading, settle: false),
    _Surface('itinerary_empty', _itineraryEmpty),
    _Surface('itinerary_retryable_error', _itineraryError),
    _Surface('search_retryable_error', _searchError, prepare: _prepareSearch),
    _Surface('attendance_loading', _attendanceLoading, settle: false),
    _Surface('attendance_empty', _attendanceEmpty),
    _Surface('attendance_retryable_error', _attendanceError),
    _Surface('currency_loading', _currencyLoading, settle: false),
    _Surface('currency_empty', _currencyEmpty),
    _Surface('currency_retryable_error', _currencyError),
    _Surface('map_loading', _mapLoading, settle: false),
    _Surface('map_empty', _mapEmpty),
    _Surface('map_retryable_error', _mapError),
    _Surface('history_loading', _historyLoading, settle: false),
    _Surface('history_empty', _historyEmpty),
    _Surface('history_retryable_error', _historyError),
    _Surface('share_empty', _shareEmpty, overrides: _shareEmptyOverrides),
    _Surface(
      'share_retryable_error',
      _shareError,
      overrides: _shareErrorOverrides,
    ),
  ]) {
    register(
      surface,
      const Size(390, 844),
      Brightness.light,
      state: surface.name.split('_').skip(1).join('_'),
    );
  }
}

class _Surface {
  const _Surface(
    this.name,
    this.build, {
    this.overrides = const [],
    this.prepare,
    this.settle = true,
  });
  final String name;
  final Widget Function() build;
  final List<Override> overrides;
  final Future<void> Function(WidgetTester)? prepare;
  final bool settle;
}

Future<void> _capture(
  WidgetTester tester,
  _Surface surface,
  Size size,
  Brightness brightness, {
  required String state,
}) async {
  debugPrint(
    '[visual] start ${surface.name} ${size.width.toInt()}x${size.height.toInt()} ${brightness.name}',
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  await tester.pumpWidget(const SizedBox.shrink());
  debugPrint('[visual] previous surface disposed');
  final app = RepaintBoundary(
    key: _captureKey,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _qaTheme(lightTheme),
      darkTheme: _qaTheme(darkTheme),
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: surface.build(),
    ),
  );
  await tester.pumpWidget(
    surface.overrides.isEmpty
        ? app
        : ProviderScope(overrides: surface.overrides, child: app),
  );
  debugPrint('[visual] surface mounted');
  await tester.pump();
  if (surface.settle) {
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump();
    }
  }
  debugPrint('[visual] render frames complete');
  if (surface.prepare != null) {
    await surface.prepare!(tester);
    await tester.pump();
    debugPrint('[visual] preparation complete');
  }
  final exception = tester.takeException();
  expect(
    exception,
    isNull,
    reason: '${surface.name} ${size.width} ${brightness.name}',
  );
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  debugPrint('[visual] boundary ready');
  final filename =
      '${surface.name}_${size.width.toInt()}x${size.height.toInt()}_${brightness.name}.png';
  final file = File('${_output.path}/$filename');
  final bytes = await tester
      .runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          debugPrint('[visual] image rendered');
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('PNG encoding returned no data');
          final bytes = data.buffer.asUint8List();
          await file.writeAsBytes(bytes, flush: true);
          return bytes.length;
        } finally {
          image.dispose();
        }
      })
      .timeout(const Duration(seconds: 15));
  debugPrint('[visual] wrote $filename ($bytes bytes)');
  _records.add({
    'surface': surface.name,
    'state': state,
    'viewport': {
      'width': size.width.toInt(),
      'height': size.height.toInt(),
      'dpr': 1,
    },
    'theme': brightness.name,
    'png': filename,
    'bytes': file.lengthSync(),
  });
}

Future<void> _loadFonts() async {
  final suit =
      FontLoader('SUIT')
        ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Medium.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Bold.ttf'));
  await suit.load();
  final latinFallback = FontLoader('Roboto')
    ..addFont(_fileData(robotoRegularFontPath));
  await latinFallback.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(_fileData(materialIconsFontPath));
  await icons.load();
}

Future<ByteData> _fileData(String path) async =>
    ByteData.sublistView(await File(path).readAsBytes());

ThemeData _qaTheme(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.apply(fontFamilyFallback: const ['Roboto']),
  primaryTextTheme: theme.primaryTextTheme.apply(
    fontFamilyFallback: const ['Roboto'],
  ),
);

String _git(List<String> args) {
  final result = Process.runSync(
    'git',
    args,
    workingDirectory: Directory.current.path,
  );
  return (result.stdout as String).trim();
}

Widget _scope(List<Override> overrides, Widget child) =>
    ProviderScope(overrides: overrides, child: child);

Widget _creation() => _scope([
  globalTripGatewayProvider.overrideWithValue(_TripGateway()),
  currentWorkspaceViewerProvider.overrideWithValue(null),
], const GlobalTripCreateScreen());

Widget _picker() => _scope([
  globalTripGatewayProvider.overrideWithValue(_TripGateway()),
  currentWorkspaceViewerProvider.overrideWithValue(null),
], GlobalCityPickerScreen(initialSelections: _selections));

Widget _route() => _scope([
  globalTripGatewayProvider.overrideWithValue(_TripGateway(stops: _stops)),
  currentWorkspaceViewerProvider.overrideWithValue(
    const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
  ),
  currentUserTripWorkspaceProvider.overrideWith(_StaticWorkspace.new),
], const TripRouteEditorScreen(tripId: 'trip'));

Widget _routeEmpty() => _scope([
  globalTripGatewayProvider.overrideWithValue(_TripGateway()),
  currentWorkspaceViewerProvider.overrideWithValue(
    const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
  ),
], const TripRouteEditorScreen(tripId: 'trip'));

Widget _routeReadonly() => _scope([
  globalTripGatewayProvider.overrideWithValue(
    _TripGateway(stops: _stops, role: 'viewer'),
  ),
  currentWorkspaceViewerProvider.overrideWithValue(
    const WorkspaceViewerIdentity(userId: 'viewer', generation: 1),
  ),
], const TripRouteEditorScreen(tripId: 'trip'));

Widget _routeError() => _scope([
  globalTripGatewayProvider.overrideWithValue(_TripGateway(failStops: true)),
  currentWorkspaceViewerProvider.overrideWithValue(
    const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
  ),
], const TripRouteEditorScreen(tripId: 'trip'));

Widget _itinerary() => _itineraryScope(_ItineraryLoaded.new);
Widget _wishlist() => _itineraryScope(_ItineraryLoaded.new);
Widget _itineraryLoading() => _itineraryScope(_ItineraryLoading.new);
Widget _itineraryEmpty() => _itineraryScope(_ItineraryEmpty.new);
Widget _itineraryError() => _itineraryScope(_ItineraryError.new);

Widget _itineraryScope(GlobalItineraryController Function() controller) =>
    _scope([
      globalItineraryControllerProvider.overrideWith(controller),
      currentUserProvider.overrideWithValue(null),
      currentUserTripWorkspaceProvider.overrideWith(_StaticWorkspace.new),
    ], const GlobalItineraryScreen(tripId: 'trip'));

Widget _search() => _searchScope(_itineraryGateway());
Widget _searchError() => _searchScope(_itineraryGateway(searchFails: true));
Widget _searchScope(GlobalItineraryGateway gateway) => _scope(
  [
    globalItineraryGatewayProvider.overrideWithValue(gateway),
    currentUserProvider.overrideWithValue(null),
  ],
  Scaffold(
    body: ContextualPlaceSearchSheet(
      tripId: 'trip',
      stops: _stops,
      initialStopId: 'milan',
      onPlaceSelected: (_, __) async => const Result.success(null),
      onManualSave: (_, __) async => const Result.success(null),
    ),
  ),
);

Widget _contextConfirm() => _scope(
  const [],
  Scaffold(
    body: SafeArea(
      child: ScheduleContextEditor(
        schedule: _schedules.last,
        stops: _stops,
        confirmingWishlist: true,
        onSave: (_) {},
      ),
    ),
  ),
);

Widget _attendance() => _attendanceScope(_AttendanceLoaded.new);
Widget _attendanceLoading() => _attendanceScope(_AttendanceLoading.new);
Widget _attendanceEmpty() => _attendanceScope(_AttendanceEmpty.new);
Widget _attendanceError() => _attendanceScope(_AttendanceError.new);
Widget _attendanceScope(PartialAttendanceController Function() controller) =>
    _scope([
      partialAttendanceControllerProvider.overrideWith(controller),
      currentUserProvider.overrideWithValue(_owner),
      currentWorkspaceViewerProvider.overrideWithValue(
        const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
      ),
      currentUserTripWorkspaceProvider.overrideWith(_AttendanceWorkspace.new),
    ], const PartialAttendanceScreen(tripId: 'trip'));

Widget _currencyComplete() => Scaffold(
  body: SafeArea(
    child: ListView(
      padding: AppSpacing.all24,
      children: [
        TripCurrencySummaryCard(
          summary: TripCurrencySummary(
            baseCurrency: 'KRW',
            confirmedTotalMinor: BigInt.from(2489200),
            draftCount: BigInt.zero,
            isComplete: true,
          ),
          baseExponent: 0,
          legacyOrMissingShareCount: 0,
        ),
        Gaps.h12,
        CurrencyAmountCard(
          title: '취리히 중앙역 호텔',
          originalAmountMinor: BigInt.from(18450),
          originalCurrency: 'CHF',
          originalExponent: 2,
          baseAmountMinor: BigInt.from(286420),
          baseCurrency: 'KRW',
          baseExponent: 0,
          fx: FxSnapshot.reference(
            rate: '1552.411924',
            provider: 'ECB reference',
            quotedAt: DateTime.utc(2026, 6, 1),
            rateDate: '2026-06-01',
            fetchedAt: DateTime.utc(2026, 6, 1, 1),
          ),
        ),
        Gaps.h12,
        CurrencyAmountCard(
          title: '밀라노 저녁 식사',
          originalAmountMinor: BigInt.from(8650),
          originalCurrency: 'EUR',
          originalExponent: 2,
          baseAmountMinor: BigInt.from(137940),
          baseCurrency: 'KRW',
          baseExponent: 0,
          fx: FxSnapshot.manualActual(rate: '1594.682081'),
        ),
      ],
    ),
  ),
);

Widget _currencyMissing() => _currencyPanel(
  catalog: Future.value(Result.success(_catalog)),
  ledgers: Future.value(Result.success([_ledger])),
  drafts: Future.value(Result.success([_draft])),
  summary: Future.value(
    Result.success(
      TripCurrencySummary(
        baseCurrency: 'KRW',
        confirmedTotalMinor: BigInt.from(424360),
        draftCount: BigInt.one,
        isComplete: false,
      ),
    ),
  ),
);

Widget _currencyLoading() => _currencyPanel(
  catalog: Completer<Result<List<CurrencyCatalogEntry>, Exception>>().future,
  ledgers: Completer<Result<List<ExpenseCurrencyLedger>, Exception>>().future,
  drafts: Completer<Result<List<ExpenseCurrencyDraft>, Exception>>().future,
  summary: Completer<Result<TripCurrencySummary, Exception>>().future,
);

Widget _currencyEmpty() => _currencyPanel(
  catalog: Future.value(Result.success(_catalog)),
  ledgers: Future.value(const Result.success([])),
  drafts: Future.value(const Result.success([])),
  summary: Future.value(
    Result.success(
      TripCurrencySummary(
        baseCurrency: 'KRW',
        confirmedTotalMinor: BigInt.zero,
        draftCount: BigInt.zero,
        isComplete: true,
      ),
    ),
  ),
);

Widget _currencyError() => _currencyPanel(
  catalog: Future.value(Result.failure(Exception('catalog unavailable'))),
  ledgers: Future.value(const Result.success([])),
  drafts: Future.value(const Result.success([])),
  summary: Future.value(
    Result.success(
      TripCurrencySummary(
        baseCurrency: 'KRW',
        confirmedTotalMinor: BigInt.zero,
        draftCount: BigInt.zero,
        isComplete: false,
      ),
    ),
  ),
);

Widget _currencyPanel({
  required Future<Result<List<CurrencyCatalogEntry>, Exception>> catalog,
  required Future<Result<List<ExpenseCurrencyLedger>, Exception>> ledgers,
  required Future<Result<List<ExpenseCurrencyDraft>, Exception>> drafts,
  required Future<Result<TripCurrencySummary, Exception>> summary,
}) => _scope(
  [
    currencyCatalogProvider.overrideWith((_) => catalog),
    tripCurrencyLedgersProvider.overrideWith((_, __) => ledgers),
    tripCurrencyDraftsProvider.overrideWith((_, __) => drafts),
    tripCurrencySummaryProvider.overrideWith((_, __) => summary),
    currentUserProvider.overrideWithValue(_owner),
  ],
  const Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: AppSpacing.all24,
        child: TripCurrencyPanel(workspace: _workspace),
      ),
    ),
  ),
);

final _baseCurrencyOverrides = <Override>[
  currentUserProvider.overrideWithValue(_owner),
  globalCurrencyActionsProvider.overrideWith(_StaticCurrencyActions.new),
  currencyCatalogProvider.overrideWith(
    (_) async => const Result.success(_catalog),
  ),
  tripCurrencyLedgersProvider.overrideWith(
    (_, __) async => Result.success([_ledger]),
  ),
];

Widget _baseCurrencyReview() => Builder(
  builder:
      (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed:
                () => showTripBaseCurrencyReviewSheet(
                  context: context,
                  workspace: _workspace,
                ),
            child: const Text('기준 통화 변경'),
          ),
        ),
      ),
);

Future<void> _verifyMap(WidgetTester tester) async {
  expect(
    find.byKey(const ValueKey('country-visit-map-canvas')),
    findsOneWidget,
  );
  expect(find.text('3개국 · 3개 도시 · 4번의 여행'), findsOneWidget);
  for (final (iso, name, count) in const [
    ('IT', '이탈리아', 2),
    ('CH', '스위스', 1),
    ('GB', '영국', 1),
  ]) {
    final row = find.byKey(ValueKey('visit-country-$iso'));
    expect(find.descendant(of: row, matching: find.text(name)), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('$count번의 여행')),
      findsOneWidget,
    );
  }
  expect(find.text('방문 기록 없음'), findsNothing);
}

Future<void> _verifyCountryDetail(WidgetTester tester) async {
  expect(
    find.byKey(const ValueKey('country-visit-map-canvas')),
    findsOneWidget,
  );
  expect(find.text('이탈리아'), findsOneWidget);
  expect(find.text('2번의 여행 · 1개 도시'), findsOneWidget);
  final city = find.byKey(const ValueKey('visit-city-milan'));
  expect(find.descendant(of: city, matching: find.text('밀라노')), findsOneWidget);
  expect(find.descendant(of: city, matching: find.text('2회')), findsOneWidget);
  for (final id in ['known', 'known-return']) {
    final row = find.byKey(ValueKey('visit-journey-$id'));
    expect(
      find.descendant(of: row, matching: find.text('밀라노')),
      findsOneWidget,
    );
  }
  expect(find.text('개인 방문 기록'), findsNWidgets(2));
  expect(find.text('도시 이름 없음'), findsNothing);
  expect(find.text('표시할 방문 기록이 없어요.'), findsNothing);
}

Widget _map() => _mapScope();
Widget _countryDetail() => _mapScope(detail: true);
Widget _mapLoading() => _mapScope(controller: _MapLoading.new);
Widget _mapEmpty() => _mapScope(controller: _MapEmpty.new);
Widget _mapError() => _mapScope(controller: _MapError.new);
Widget _mapScope({
  VisitMapController Function()? controller,
  bool detail = false,
}) => _scope(
  [
    visitMapAccountKeyProvider.overrideWithValue(('owner', 1)),
    if (controller == null)
      visitMapGatewayProvider.overrideWithValue(_MapLoaded())
    else
      visitMapControllerProvider.overrideWith(controller),
    worldGeometryControllerProvider.overrideWith(_StaticGeometry.new),
  ],
  detail
      ? const CountryVisitDetailScreen(countryIso2: 'IT')
      : const PersonalVisitMapScreen(
        onOpenCountry: _noopCountry,
        onOpenHistory: _noop,
        onAddVisit: _noop,
        onShare: _noop,
      ),
);

Widget _history() => _historyScope(_historyGateway());
Widget _historyLoading() => _historyScope(_historyGateway(pending: true));
Widget _historyEmpty() => _historyScope(_historyGateway(empty: true));
Widget _historyError() => _historyScope(_historyGateway(fail: true));
Widget _confirmHistory() =>
    _manualScope(const ConfirmTripVisitScreen(tripId: 'trip'));
Widget _historyScope(PersonalHistoryGateway gateway) => _scope([
  personalHistoryGatewayProvider.overrideWithValue(gateway),
  personalHistoryAccountKeyProvider.overrideWithValue('owner:1'),
], const PersonalHistoryScreen(onAddManual: _noop));

Widget _manual() =>
    _manualScope(const ManualVisitScreen(onPickDestinations: _pick));
Widget _manualUnknown() =>
    _manualScope(ManualVisitScreen(journey: _unknownJourney));
Widget _manualReadonly() =>
    _manualScope(ManualVisitScreen(journey: _importedJourney));
Widget _manualScope(Widget child) => _scope([
  personalHistoryGatewayProvider.overrideWithValue(_historyGateway()),
  personalHistoryAccountKeyProvider.overrideWithValue('owner:1'),
  personalHistoryViewerIdProvider.overrideWithValue('owner'),
], child);

final _shareOverrides = <Override>[
  visitShareControllerProvider.overrideWith(_ShareLoaded.new),
  worldGeometryControllerProvider.overrideWith(_StaticGeometry.new),
];
final _shareEmptyOverrides = <Override>[
  visitShareControllerProvider.overrideWith(_ShareEmpty.new),
  worldGeometryControllerProvider.overrideWith(_StaticGeometry.new),
];
final _shareErrorOverrides = <Override>[
  visitShareControllerProvider.overrideWith(_ShareError.new),
  worldGeometryControllerProvider.overrideWith(_StaticGeometry.new),
];

Widget _share() => VisitShareScreen(
  summary: _summary,
  destinations: _visitDestinations,
  nickname: '민서',
);

Widget _shareEmpty() => const VisitShareScreen(
  summary: PersonalVisitSummary(journeyCount: 0, countries: [], cities: []),
  destinations: [],
);

Widget _shareError() => const VisitShareScreen(summary: _summary);

Future<void> _verifyPicker(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(find.text('London'), findsOneWidget);
  expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
  expect(
    tester.widget<ElevatedButton>(find.byType(ElevatedButton)).enabled,
    isTrue,
  );
  expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
  expect(find.text('다녀옴 1회'), findsOneWidget);
  expect(find.text('다시 시도'), findsNothing);
  final chips = tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data)
      .whereType<String>()
      .where((text) => text.endsWith(' ×'));
  expect(chips, ['Zürich · CH ×', 'Milan · IT ×', 'London · GB ×']);
}

Future<void> _prepareCreation(WidgetTester tester) async {
  _setTextWithoutFocus(
    tester,
    find.byKey(const Key('trip-title')),
    '유럽 세 도시 여행',
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(GlobalTripCreateScreen)),
  );
  final controller = container.read(
    globalTripCreateControllerProvider.notifier,
  );
  controller.setDates(
    DateTimeRangeValue(DateTime(2026, 6, 1), DateTime(2026, 6, 9)),
  );
  controller.setDestinations(_selections);
}

Future<void> _prepareSearch(WidgetTester tester) async {
  _setTextWithoutFocus(
    tester,
    find.byKey(const Key('contextual-place-query')),
    '두오모',
  );
  await tester.tap(find.byTooltip('검색'));
  await tester.pump();
}

void _setTextWithoutFocus(WidgetTester tester, Finder field, String value) {
  final editable = find.descendant(
    of: field,
    matching: find.byType(EditableText),
  );
  tester
      .state<EditableTextState>(editable)
      .updateEditingValue(TextEditingValue(text: value));
}

Future<void> _prepareWishlist(WidgetTester tester) async {
  await tester.tap(find.text('Milan'));
  await tester.pump();
  await _selectItineraryCategory(tester, '관광');
}

Future<void> _prepareWishlistEmpty(WidgetTester tester) async {
  await tester.tap(find.text('London'));
  await tester.pump();
  await _selectItineraryCategory(tester, '관광');
}

Future<void> _selectItineraryCategory(
  WidgetTester tester,
  String category,
) async {
  final screen = tester.widget<GlobalItineraryScreen>(
    find.byType(GlobalItineraryScreen),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(GlobalItineraryScreen)),
  );
  container
      .read(globalItineraryControllerProvider(screen.tripId).notifier)
      .selectCategory(category);
  await tester.pump();
}

Future<void> _openBaseCurrencyReview(WidgetTester tester) async {
  await tester.tap(find.text('기준 통화 변경'));
  await tester.pump();
  final route = ModalRoute.of(tester.element(find.byType(BottomSheet)));
  await tester.pump(route!.transitionDuration);
}

Future<void> _prepareCityShare(WidgetTester tester) async {
  await tester.tap(find.text('국가와 도시 공유'));
}

Future<void> _openStopEditor(WidgetTester tester) async {
  await tester.tap(find.byTooltip('구간 수정').last);
}

Future<void> _submitCreation(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('create-trip-submit')));
}

void _noop() {}
void _noopCountry(String _) {}
Future<List<GlobalDestinationSelection>?> _pick(
  BuildContext _,
  List<GlobalDestinationSelection> __,
) async => _selections;

const _owner = User(
  id: 'owner',
  appMetadata: {},
  userMetadata: {'name': '민서'},
  aud: 'authenticated',
  createdAt: '2026-01-01T00:00:00Z',
);

const _countries = [
  CountryOption(iso2: 'CH', nameEn: 'Switzerland', defaultCurrency: 'CHF'),
  CountryOption(iso2: 'IT', nameEn: 'Italy', defaultCurrency: 'EUR'),
  CountryOption(iso2: 'GB', nameEn: 'United Kingdom', defaultCurrency: 'GBP'),
  CountryOption(iso2: 'CA', nameEn: 'Canada', defaultCurrency: 'CAD'),
  CountryOption(iso2: 'KR', nameEn: 'South Korea', defaultCurrency: 'KRW'),
];

const _zurich = CatalogCity(
  cityId: 'zurich',
  countryIso2: 'CH',
  admin1Code: 'ZH',
  admin1Name: 'Zurich',
  name: 'Zürich',
  nameAscii: 'Zurich',
  latitude: 47.3769,
  longitude: 8.5417,
  timezone: 'Europe/Zurich',
  population: 402762,
  personalVisitCount: 2,
  nextAfterPopulation: 402762,
  nextAfterCityId: 'zurich',
);
const _lucerne = CatalogCity(
  cityId: 'lucerne',
  countryIso2: 'CH',
  admin1Code: 'LU',
  admin1Name: 'Lucerne',
  name: 'Lucerne',
  nameAscii: 'Lucerne',
  latitude: 47.0502,
  longitude: 8.3093,
  timezone: 'Europe/Zurich',
  population: 81592,
  personalVisitCount: 1,
  nextAfterPopulation: 81592,
  nextAfterCityId: 'lucerne',
);
const _milan = CatalogCity(
  cityId: 'milan',
  countryIso2: 'IT',
  admin1Code: '25',
  admin1Name: 'Lombardy',
  name: 'Milan',
  nameAscii: 'Milan',
  latitude: 45.4642,
  longitude: 9.19,
  timezone: 'Europe/Rome',
  population: 1370000,
  personalVisitCount: 1,
  nextAfterPopulation: 1370000,
  nextAfterCityId: 'milan',
);
const _london = CatalogCity(
  cityId: 'london',
  countryIso2: 'GB',
  admin1Code: 'ENG',
  admin1Name: 'England',
  name: 'London',
  nameAscii: 'London',
  latitude: 51.5074,
  longitude: -0.1278,
  timezone: 'Europe/London',
  population: 8982000,
  personalVisitCount: 1,
  nextAfterPopulation: 8982000,
  nextAfterCityId: 'london',
);

final _selections = [
  GlobalDestinationSelection.catalog(_zurich).withCountryName('Switzerland'),
  GlobalDestinationSelection.catalog(_milan).withCountryName('Italy'),
  GlobalDestinationSelection.catalog(_london).withCountryName('United Kingdom'),
];

final _stops = [
  _stop('zurich-stop', 0, _zurich, '2026-06-01', '2026-06-04'),
  _stop('milan', 1, _milan, '2026-06-04', '2026-06-07'),
  _stop('london-stop', 2, _london, null, null),
];

TripStop _stop(
  String id,
  int position,
  CatalogCity city,
  String? start,
  String? end,
) => TripStop(
  id: id,
  tripId: 'trip',
  destinationId: city.cityId,
  position: position,
  localStartDate: start,
  localEndDate: end,
  timezone: city.timezone,
  visitKind: 'visited',
  createdBy: 'owner',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  destination: DestinationIdentity(
    id: city.cityId,
    scope: 'city',
    cityId: city.cityId,
    countryIso2: city.countryIso2,
    admin1Code: city.admin1Code,
    admin1Name: city.admin1Name,
    cityName: city.name,
    latitude: city.latitude,
    longitude: city.longitude,
    timezone: city.timezone,
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'owner',
    confirmedAt: '2026-01-01T00:00:00Z',
  ),
);

final _schedules = [
  _schedule(
    'morning',
    '취리히 구시가지 산책',
    '2026-06-04',
    '09:00',
    'zurich-stop',
    '관광',
  ),
  _schedule(
    'transfer',
    '취리히에서 밀라노 이동',
    '2026-06-04',
    '13:10',
    null,
    '이동',
    departure: 'zurich-stop',
    arrival: 'milan',
  ),
  _schedule('dinner', '밀라노 현지 저녁 식사', '2026-06-04', '19:30', 'milan', '식사'),
  _schedule('duomo', '두오모 대성당과 옥상 테라스', '2026-06-05', null, 'milan', '관광'),
  _schedule(
    'wishlist',
    '브레라 미술관 후보',
    null,
    null,
    'milan',
    '관광',
    status: 'wishlist',
  ),
];

GlobalSchedule _schedule(
  String id,
  String title,
  String? date,
  String? time,
  String? stop,
  String category, {
  String status = 'confirmed',
  String? departure,
  String? arrival,
}) => GlobalSchedule(
  id: id,
  tripId: 'trip',
  placeId: null,
  title: title,
  description: jsonEncode({'memo': '원래 메모 유지', 'category': category}),
  startAt: null,
  endAt: null,
  sortOrder: _scheduleOrder++,
  createdBy: 'owner',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  status: status,
  stopId: stop,
  departureStopId: departure,
  arrivalStopId: arrival,
  localStartDate: date,
  localStartTime: time,
  timezone:
      date == null
          ? null
          : (stop == 'zurich-stop' ? 'Europe/Zurich' : 'Europe/Rome'),
  localEndDate: null,
  localEndTime: null,
  endTimezone: null,
  votes:
      status == 'wishlist'
          ? const [
            ScheduleVoteRecord(
              id: 'vote',
              tripId: 'trip',
              scheduleId: 'wishlist',
              userId: 'owner',
              vote: true,
              createdAt: '2026-01-01T00:00:00Z',
            ),
          ]
          : const [],
);
num _scheduleOrder = 0;

class _ItineraryLoaded extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) =>
      GlobalItineraryState(stops: _stops, schedules: _schedules);
}

class _ItineraryLoading extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) =>
      const GlobalItineraryState(isLoading: true);
}

class _ItineraryEmpty extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) => const GlobalItineraryState();
}

class _ItineraryError extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) =>
      const GlobalItineraryState(error: '일정을 불러오지 못했어요.');
}

class _AttendanceLoaded extends PartialAttendanceController {
  @override
  PartialAttendanceState build(String tripId) => PartialAttendanceState(
    stops: _stops,
    preference: const PersonalItineraryPreference(
      tripId: 'trip',
      userId: 'owner',
      startDate: '2026-06-04',
      endDate: '2026-06-07',
      updatedAt: 'now',
    ),
    followsTrip: false,
    startDate: '2026-06-04',
    endDate: '2026-06-07',
  );
}

class _AttendanceLoading extends PartialAttendanceController {
  @override
  PartialAttendanceState build(String tripId) =>
      const PartialAttendanceState(loading: true);
}

class _AttendanceEmpty extends PartialAttendanceController {
  @override
  PartialAttendanceState build(String tripId) => const PartialAttendanceState();
}

class _AttendanceError extends PartialAttendanceController {
  @override
  PartialAttendanceState build(String tripId) =>
      const PartialAttendanceState(error: '내 참여 날짜를 불러오지 못했어요.');
}

class _ShareLoaded extends VisitShareController {
  @override
  VisitShareState build() => const VisitShareState();
}

class _ShareEmpty extends VisitShareController {
  @override
  VisitShareState build() => const VisitShareState();
}

class _ShareError extends VisitShareController {
  @override
  VisitShareState build() => const VisitShareState();
}

class _MapLoaded extends VisitMapGateway {
  _MapLoaded()
    : super(
        getSummary: () async => Result.success(_mapSummary),
        listCountries: () async => const Result.success(_countries),
        listAllDestinations: () => fail('Unexpected full visit ledger read'),
        getCountryPage: (iso, {afterJourneyId}) async {
          expect(iso, 'IT');
          expect(afterJourneyId, isNull);
          final milan = _visitDestinations.singleWhere(
            (d) => d.cityId == 'milan',
          );
          final returnVisit = PersonalVisitDestination(
            id: 'vd-milan-return',
            journeyId: 'known-return',
            sourceStopId: null,
            destinationId: milan.destinationId,
            countryIso2: milan.countryIso2,
            admin1Code: milan.admin1Code,
            cityId: milan.cityId,
            cityName: milan.cityName,
            latitude: milan.latitude,
            longitude: milan.longitude,
            timezone: milan.timezone,
            visitKind: PersonalVisitKind.visited,
            localStartDate: null,
            localEndDate: null,
          );
          return Result.success((
            journeys: {
              milan.journeyId: [milan],
              returnVisit.journeyId: [returnVisit],
            },
            next: null,
          ));
        },
      );

  static final _mapSummary = PersonalVisitSummary(
    journeyCount: _summary.journeyCount,
    countries: [
      for (final country in _summary.countries)
        PersonalVisitCountrySummary(
          countryIso2: country.countryIso2,
          visitCount: country.visitCount,
          detailedJourneyCount: country.visitCount,
        ),
    ],
    cities: _summary.cities.map(_locatedCity).toList(),
  );

  static PersonalVisitCitySummary _locatedCity(PersonalVisitCitySummary city) {
    final stop = _visitDestinations.singleWhere((d) => d.cityId == city.cityId);
    return PersonalVisitCitySummary(
      cityId: city.cityId,
      countryIso2: city.countryIso2,
      visitCount: city.visitCount,
      cityName: stop.cityName,
      latitude: stop.latitude,
      longitude: stop.longitude,
    );
  }
}

class _MapLoading extends VisitMapController {
  @override
  VisitMapState build() => const VisitMapState();
}

class _MapEmpty extends VisitMapController {
  @override
  VisitMapState build() => const VisitMapState(status: VisitMapLoadStatus.data);
}

class _MapError extends VisitMapController {
  @override
  VisitMapState build() => const VisitMapState(
    status: VisitMapLoadStatus.error,
    errorMessage: '방문 지도를 불러오지 못했어요.',
  );
}

class _StaticGeometry extends WorldGeometryController {
  @override
  WorldGeometryState build() => WorldGeometryState(
    status: WorldGeometryLoadStatus.data,
    countries: _worldGeometry,
  );
}

class _StaticCurrencyActions extends GlobalCurrencyActions {
  @override
  GlobalCurrencyActionState build(String tripId) =>
      const GlobalCurrencyActionState();
}

class _StaticWorkspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);
}

class _AttendanceWorkspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) => TripWorkspaceState.success(
    _workspace.copyWith(
      members: const [
        TripMember(id: 'owner', name: '민서', role: 'owner', status: 'accepted'),
        TripMember(id: 'mate', name: '현우', role: 'editor', status: 'accepted'),
      ],
    ),
  );
}

class _TripGateway implements DestinationDiscoveryGateway {
  _TripGateway({
    List<TripStop> stops = const [],
    this.role = 'editor',
    this.failStops = false,
  }) : stops = List.of(stops);
  final List<TripStop> stops;
  final String? role;
  final bool failStops;

  // Keep the visual fixture's existing IDs, visit badges and selection order.
  // York is searchable but should not appear on the initial London screen.
  late final PickerCatalog _catalog = _visualCatalog();

  PickerCatalog _visualCatalog() {
    final catalog = PickerCatalog();
    final york = catalog.byName('GB', '요크');
    final vancouver = catalog.byName('CA', '밴쿠버');
    catalog.featuredByCountry
      ..remove('JP')
      ..addAll({
        'CH': const [_zurich, _lucerne],
        'IT': const [_milan],
        'GB': const [_london],
        'CA': [vancouver],
      });
    catalog.citiesByCountry
      ..clear()
      ..addAll(catalog.featuredByCountry)
      ..['GB'] = [_london, york];
    return catalog;
  }

  @override
  Future<Result<DestinationPage, Exception>> discoverDestinations({
    required String? countryIso2,
    String? query,
    List<Object?>? cursor,
    int limit = 30,
  }) => _catalog.discoverDestinations(
    countryIso2: countryIso2,
    query: query,
    cursor: cursor,
    limit: limit,
  );

  @override
  Future<Result<List<CatalogCity>, Exception>> resolveDestinationIds(
    Iterable<String> cityIds,
  ) => _catalog.resolveDestinationIds(cityIds);

  @override
  Future<Result<List<CountryOption>, Exception>> listCountries() async =>
      const Result.success(_countries);
  @override
  Future<Result<List<CatalogCity>, Exception>> browseCities({
    required String? countryIso2,
    String? query,
    int? afterPopulation,
    String? afterCityId,
    int limit = 30,
  }) => _catalog.browseCities(
    countryIso2: countryIso2,
    query: query,
    afterPopulation: afterPopulation,
    afterCityId: afterCityId,
    limit: limit,
  );

  @override
  Future<Result<String, Exception>> createTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String country,
    required String city,
    required String currency,
  }) async => const Result.success('trip');
  @override
  Future<Result<String, Exception>> confirmDestination({
    required String tripId,
    required GlobalDestinationSelection selection,
  }) async => Result.success(selection.key);
  @override
  Future<Result<String?, Exception>> acceptedRoleFor({
    required String tripId,
    required String userId,
  }) async => Result.success(role);
  @override
  Future<Result<List<TripStop>, Exception>> listStops(String tripId) async =>
      failStops
          ? Result.failure(Exception('구간을 불러오지 못했습니다.'))
          : Result.success(stops);
  @override
  Future<Result<TripStop, Exception>> upsertStop({
    required String? stopId,
    required String tripId,
    required String destinationId,
    required int position,
    required String? localStartDate,
    required String? localEndDate,
    required String? timezone,
  }) async => Result.success(stops.first);
  @override
  Future<Result<List<TripStop>, Exception>> reorderStops({
    required String tripId,
    required List<String> orderedStopIds,
  }) async => Result.success(stops);
  @override
  Future<Result<void, Exception>> deleteStop(String stopId) async =>
      const Result.success(null);
}

GlobalItineraryGateway _itineraryGateway({
  bool pending = false,
  bool empty = false,
  bool fail = false,
  bool searchFails = false,
}) {
  final waitingStops = Completer<Result<List<TripStop>, Exception>>();
  final waitingSchedules = Completer<Result<List<GlobalSchedule>, Exception>>();
  return GlobalItineraryGateway(
    listStops:
        (_) =>
            pending
                ? waitingStops.future
                : Future.value(
                  fail
                      ? Result.failure(Exception('일정 구간 서버 오류'))
                      : Result.success(empty ? <TripStop>[] : _stops),
                ),
    listSchedules:
        (_) =>
            pending
                ? waitingSchedules.future
                : Future.value(
                  fail
                      ? Result.failure(Exception('일정 서버 오류'))
                      : Result.success(empty ? <GlobalSchedule>[] : _schedules),
                ),
    searchGooglePlaces:
        ({
          required query,
          maxResultCount = 5,
          searchKind = 'place',
          required context,
        }) async =>
            searchFails
                ? Result.failure(Exception('검색 서버에 연결할 수 없어요.'))
                : Result.success([
                  GooglePlaceSearchResult(
                    name: 'Duomo di Milano',
                    address: 'Piazza del Duomo, Milano',
                    latitude: 45.4641,
                    longitude: 9.1919,
                    category: '관광',
                    coverImage: '',
                    photoName: null,
                    photoUrl: null,
                    provider: 'google',
                    providerPlaceId: 'duomo',
                    countryIso2: 'IT',
                    admin1Name: 'Lombardy',
                    cityName: 'Milan',
                    searchContext: GoogleSearchContext(
                      tripId: 'trip',
                      stopId: context.stopId,
                      cityId: 'milan',
                    ),
                  ),
                  const GooglePlaceSearchResult(
                    name: 'Duomo di Firenze',
                    address: 'Firenze, Toscana',
                    latitude: 43.7731,
                    longitude: 11.256,
                    category: '관광',
                    coverImage: '',
                    photoName: null,
                    photoUrl: null,
                    provider: 'google',
                    providerPlaceId: 'florence',
                    countryIso2: 'IT',
                    admin1Name: 'Toscana',
                    cityName: 'Florence',
                    searchContext: GoogleSearchContext(
                      tripId: 'trip',
                      stopId: null,
                      cityId: 'florence',
                    ),
                  ),
                ]),
    listStopAttendance:
        (stopId) async => Result.success([
          StopAttendance(
            stopId: stopId,
            userId: 'owner',
            status: 'attending',
            joinLocalDate: stopId == 'milan' ? '2026-06-04' : null,
            joinLocalTime: stopId == 'milan' ? '18:00' : null,
            leaveLocalDate: stopId == 'milan' ? '2026-06-07' : null,
            leaveLocalTime: stopId == 'milan' ? '09:15' : null,
            timezone: stopId == 'milan' ? 'Europe/Rome' : null,
            updatedAt: 'now',
          ),
        ]),
    listScheduleAttendance:
        (id) async => Result.success([
          ScheduleAttendance(
            scheduleId: id,
            userId: 'owner',
            status: id == 'dinner' || id == 'duomo' ? 'attending' : 'declined',
            updatedAt: 'now',
          ),
        ]),
    createSchedule:
        ({
          required scheduleId,
          required tripId,
          required title,
          required description,
          required sortOrder,
          required status,
          required placeId,
          stopId,
          departureStopId,
          arrivalStopId,
          required localStartDate,
          required localStartTime,
          required timezone,
          required localEndDate,
          required localEndTime,
          required endTimezone,
        }) async => Result.success(_schedules.last),
    createPlace:
        ({
          required placeId,
          required tripId,
          required name,
          required address,
          required latitude,
          required longitude,
          required category,
          required memo,
          required destinationId,
          required provider,
          required providerPlaceId,
        }) async => Result.success(
          GlobalPlace(
            id: 'place',
            tripId: tripId,
            name: name,
            address: address,
            latitude: latitude,
            longitude: longitude,
            category: category,
            memo: memo,
            review: null,
            createdBy: 'owner',
            createdAt: 'now',
            updatedAt: 'now',
            destinationId: destinationId,
            provider: provider,
            providerPlaceId: providerPlaceId,
          ),
        ),
    saveScheduleContext:
        ({
          required scheduleId,
          required tripId,
          stopId,
          departureStopId,
          arrivalStopId,
          required localStartDate,
          required localStartTime,
          required timezone,
          required localEndDate,
          required localEndTime,
          required endTimezone,
          required status,
        }) async =>
            Result.success(_schedules.firstWhere((s) => s.id == scheduleId)),
    setMyStopAttendance:
        ({
          required stopId,
          required status,
          required joinLocalDate,
          required joinLocalTime,
          required leaveLocalDate,
          required leaveLocalTime,
          required timezone,
        }) async => Result.success(
          StopAttendance(
            stopId: stopId,
            userId: 'owner',
            status: status,
            joinLocalDate: joinLocalDate,
            joinLocalTime: joinLocalTime,
            leaveLocalDate: leaveLocalDate,
            leaveLocalTime: leaveLocalTime,
            timezone: timezone,
            updatedAt: 'now',
          ),
        ),
    setMyScheduleAttendance:
        ({required scheduleId, required status}) async => Result.success(
          ScheduleAttendance(
            scheduleId: scheduleId,
            userId: 'owner',
            status: status,
            updatedAt: 'now',
          ),
        ),
  );
}

const _catalog = [
  CurrencyCatalogEntry(code: 'KRW', exponent: 0, active: true),
  CurrencyCatalogEntry(code: 'CHF', exponent: 2, active: true),
  CurrencyCatalogEntry(code: 'EUR', exponent: 2, active: true),
  CurrencyCatalogEntry(code: 'GBP', exponent: 2, active: true),
];
final _ledger = ExpenseCurrencyLedger(
  expenseId: 'chf',
  tripId: 'trip',
  originalAmountMinor: BigInt.from(18450),
  originalCurrency: 'CHF',
  baseAmountMinor: BigInt.from(286420),
  baseCurrency: 'KRW',
  fx: FxSnapshot.manualActual(rate: '1552.411924'),
  confirmedBy: 'owner',
  confirmedAt: DateTime.utc(2026, 6, 1),
);
final _draft = ExpenseCurrencyDraft(
  id: 'gbp-draft',
  tripId: 'trip',
  scheduleId: null,
  placeId: null,
  title: '런던 애프터눈 티',
  originalAmountMinor: BigInt.from(7250),
  originalCurrency: 'GBP',
  paidBy: 'owner',
  expenseDate: '2026-06-08',
  memo: '환율 확인 필요',
  usageType: ExpenseUsageType.shared,
  participantIds: const ['owner', 'mate'],
  createdBy: 'owner',
  idempotencyKey: 'visual-fixture',
  createdAt: DateTime.utc(2026, 6, 8),
  updatedAt: DateTime.utc(2026, 6, 8),
);

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip',
    title: '유럽 세 도시 여행',
    startDate: '2026-06-01',
    endDate: '2026-06-09',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'owner', name: '민서', role: 'owner', status: 'active'),
    TripMember(id: 'mate', name: '현우', role: 'editor', status: 'active'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

final _knownJourney = PersonalVisitJourney(
  id: 'known',
  sourceTripId: null,
  title: null,
  period: PersonalVisitPeriod.month(
    startMonth: DateTime(2024, 6),
    endMonth: DateTime(2024, 6),
  ),
  isImported: false,
  createdAt: DateTime.utc(2024, 6),
  updatedAt: DateTime.utc(2024, 6),
);
final _unknownJourney = PersonalVisitJourney(
  id: 'unknown',
  sourceTripId: null,
  title: null,
  period: const PersonalVisitPeriod.unknown(),
  isImported: false,
  createdAt: DateTime.utc(2022),
  updatedAt: DateTime.utc(2022),
);
final _importedJourney = PersonalVisitJourney(
  id: 'imported',
  sourceTripId: 'deleted-trip',
  title: null,
  period: PersonalVisitPeriod.day(
    startDate: DateTime(2023, 9, 3),
    endDate: DateTime(2023, 9, 9),
  ),
  isImported: true,
  createdAt: DateTime.utc(2023, 9),
  updatedAt: DateTime.utc(2023, 9),
);
const _summary = PersonalVisitSummary(
  journeyCount: 4,
  countries: [
    PersonalVisitCountrySummary(countryIso2: 'IT', visitCount: 2),
    PersonalVisitCountrySummary(countryIso2: 'CH', visitCount: 1),
    PersonalVisitCountrySummary(countryIso2: 'GB', visitCount: 1),
  ],
  cities: [
    PersonalVisitCitySummary(cityId: 'milan', countryIso2: 'IT', visitCount: 2),
    PersonalVisitCitySummary(
      cityId: 'zurich',
      countryIso2: 'CH',
      visitCount: 1,
    ),
    PersonalVisitCitySummary(
      cityId: 'london',
      countryIso2: 'GB',
      visitCount: 1,
    ),
  ],
);
const _visitDestinations = [
  PersonalVisitDestination(
    id: 'vd-milan',
    journeyId: 'known',
    sourceStopId: null,
    destinationId: 'milan',
    countryIso2: 'IT',
    admin1Code: '25',
    cityId: 'milan',
    cityName: '밀라노',
    latitude: 45.4642,
    longitude: 9.19,
    timezone: 'Europe/Rome',
    visitKind: PersonalVisitKind.visited,
    localStartDate: null,
    localEndDate: null,
  ),
  PersonalVisitDestination(
    id: 'vd-zurich',
    journeyId: 'imported',
    sourceStopId: 'source-zurich',
    destinationId: 'zurich',
    countryIso2: 'CH',
    admin1Code: 'ZH',
    cityId: 'zurich',
    cityName: '취리히',
    latitude: 47.3769,
    longitude: 8.5417,
    timezone: 'Europe/Zurich',
    visitKind: PersonalVisitKind.visited,
    localStartDate: null,
    localEndDate: null,
  ),
  PersonalVisitDestination(
    id: 'vd-london',
    journeyId: 'imported',
    sourceStopId: 'source-london',
    destinationId: 'london',
    countryIso2: 'GB',
    admin1Code: 'ENG',
    cityId: 'london',
    cityName: '런던',
    latitude: 51.5074,
    longitude: -0.1278,
    timezone: 'Europe/London',
    visitKind: PersonalVisitKind.visited,
    localStartDate: null,
    localEndDate: null,
  ),
];

PersonalHistoryGateway _historyGateway({
  bool pending = false,
  bool empty = false,
  bool fail = false,
}) {
  final wait = Completer<Result<List<PersonalVisitJourney>, Exception>>();
  return PersonalHistoryGateway(
    listQuickCityVisits: () async => const Result.success([]),
    listJourneys:
        () =>
            pending
                ? wait.future
                : Future.value(
                  fail
                      ? Result.failure(Exception('방문 기록 서버 오류'))
                      : Result.success(
                        empty
                            ? <PersonalVisitJourney>[]
                            : [_knownJourney, _importedJourney],
                      ),
                ),
    listDestinations:
        (id) async => Result.success(
          id == 'known'
              ? [_visitDestinations.first]
              : _visitDestinations.skip(1).toList(),
        ),
    createQuickVisitJourney:
        ({required cityIds, required idempotencyKey}) async =>
            const Result.success('quick'),
    convertLegacyQuickVisitsToJourney:
        ({required cityIds, required idempotencyKey}) async =>
            const Result.success('organized'),
    addQuickCityVisits:
        ({required rows, required idempotencyKey}) async =>
            const Result.success([]),
    setQuickCityVisitCount:
        ({required cityId, required count, required idempotencyKey}) async =>
            const Result.success(true),
    convertQuickCityVisit:
        ({
          required cityId,
          required title,
          required period,
          required idempotencyKey,
        }) async => const Result.success('converted'),
    createDetailedVisitsBulk:
        ({required rows, required idempotencyKey}) async =>
            const Result.success(['detailed']),
    createManualVisit:
        ({
          required title,
          required period,
          required destinations,
          required idempotencyKey,
        }) async => const Result.success('created'),
    updateManualVisit:
        ({
          required journeyId,
          required title,
          required period,
          required destinations,
          required idempotencyKey,
        }) async => Result.success(journeyId),
    importConfirmedTripVisit:
        ({required tripId, required stopIds, required idempotencyKey}) async =>
            const Result.success('imported'),
    deleteVisit: (_) async => const Result.success(true),
    listStops: (_) async => Result.success(_stops),
    listStopAttendance:
        (stopId) async => Result.success([
          StopAttendance(
            stopId: stopId,
            userId: 'owner',
            status: 'attending',
            joinLocalDate: null,
            joinLocalTime: null,
            leaveLocalDate: null,
            leaveLocalTime: null,
            timezone: null,
            updatedAt: 'now',
          ),
        ]),
  );
}

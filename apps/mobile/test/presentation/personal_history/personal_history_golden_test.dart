import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_controller.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/past_travel_mode_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:moyeo/presentation/personal_history/quick_visit_screen.dart';

import '../../support/flutter_sdk.dart';

void main() {
  setUpAll(_loadSuitFonts);

  testWidgets('personal history renders the 390x844 light surface', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalHistoryGatewayProvider.overrideWithValue(_gateway),
          personalHistoryAccountKeyProvider.overrideWithValue('golden-user'),
        ],
        child: MaterialApp(
          theme: _goldenTheme(lightTheme),
          home: const PersonalHistoryScreen(onAddManual: _noop),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('나의 방문 기록'), findsOneWidget);
    expect(find.text('여행에서 가져옴 · 읽기 전용'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(PersonalHistoryScreen),
      matchesGoldenFile('goldens/personal_history_390x844_light.png'),
    );
  });

  testWidgets('past travel chooser renders on a phone', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: _goldenTheme(lightTheme),
        home: PastTravelModeScreen(onQuick: _noop, onDetailed: _noop),
      ),
    );
    await expectLater(
      find.byType(PastTravelModeScreen),
      matchesGoldenFile('goldens/past_travel_mode_390x844_light.png'),
    );
  });

  for (final size in const [Size(390, 844), Size(768, 1024)]) {
    testWidgets('detailed bulk entry renders ${size.width.toInt()} wide', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            personalHistoryGatewayProvider.overrideWithValue(_gateway),
            personalHistoryAccountKeyProvider.overrideWithValue('golden-user'),
          ],
          child: MaterialApp(
            theme: _goldenTheme(lightTheme),
            home: const DetailedVisitBulkScreen(),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DetailedVisitBulkScreen)),
      );
      final controller = container.read(
        detailedVisitBulkControllerProvider.notifier,
      );
      controller
        ..addJourney(const [
          PersonalHistoryDestinationSelection(
            countryIso2: 'IT',
            countryName: '이탈리아',
            cityId: 'milan',
            cityName: '밀라노',
          ),
        ])
        ..setPeriodPart(0, start: true, value: DateTime(2024, 6, 1))
        ..setPeriodPart(0, start: false, value: DateTime(2024, 6, 8))
        ..addJourney(const [
          PersonalHistoryDestinationSelection(
            countryIso2: 'JP',
            countryName: '일본',
            cityId: 'tokyo',
            cityName: '도쿄',
          ),
        ])
        ..setPrecision(1, PersonalVisitDatePrecision.year)
        ..setPeriodPart(1, start: true, value: DateTime(2023))
        ..setPeriodPart(1, start: false, value: DateTime(2023));
      await tester.pump();
      await expectLater(
        find.byType(DetailedVisitBulkScreen),
        matchesGoldenFile(
          'goldens/detailed_visit_bulk_${size.width.toInt()}x${size.height.toInt()}_light.png',
        ),
      );
    });
  }

  testWidgets('quick visit editor renders on a tablet', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(768, 1024);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personalHistoryGatewayProvider.overrideWithValue(_gateway),
          personalHistoryAccountKeyProvider.overrideWithValue('golden-user'),
        ],
        child: MaterialApp(
          theme: _goldenTheme(lightTheme),
          home: QuickVisitScreen(
            visit: _quickVisit,
            onAddDateInformation: _noopVisit,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(QuickVisitScreen),
      matchesGoldenFile('goldens/quick_visit_768x1024_light.png'),
    );
  });
}

void _noop() {}
void _noopVisit(PersonalQuickCityVisit _) {}

Future<void> _loadSuitFonts() async {
  final loader =
      FontLoader('SUIT')
        ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Medium.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Bold.ttf'));
  await loader.load();
  final latinFallback = FontLoader('Roboto')
    ..addFont(_loadFontFile(robotoRegularFontPath));
  await latinFallback.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(_loadFontFile(materialIconsFontPath));
  await icons.load();
}

ThemeData _goldenTheme(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.apply(fontFamilyFallback: const ['Roboto']),
  primaryTextTheme: theme.primaryTextTheme.apply(
    fontFamilyFallback: const ['Roboto'],
  ),
);

Future<ByteData> _loadFontFile(String path) async {
  final bytes = await File(path).readAsBytes();
  return ByteData.sublistView(bytes);
}

final _journey = PersonalVisitJourney(
  id: 'italy-visit',
  sourceTripId: 'source-trip',
  title: null,
  period: PersonalVisitPeriod.month(
    startMonth: DateTime(2024, 6),
    endMonth: DateTime(2024, 6),
  ),
  isImported: true,
  createdAt: DateTime(2024, 6, 8),
  updatedAt: DateTime(2024, 6, 8),
);

final _quickVisit = PersonalQuickCityVisit(
  cityId: 'milan',
  countryIso2: 'IT',
  cityName: '밀라노',
  timezone: 'Europe/Rome',
  undatedVisitCount: 3,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const _destination = PersonalVisitDestination(
  id: 'milan-destination',
  journeyId: 'italy-visit',
  sourceStopId: 'milan-stop',
  destinationId: 'milan',
  countryIso2: 'IT',
  admin1Code: '25',
  cityId: 'milan',
  cityName: '밀라노',
  latitude: 45.46,
  longitude: 9.19,
  timezone: 'Europe/Rome',
  visitKind: PersonalVisitKind.visited,
  localStartDate: null,
  localEndDate: null,
);

final _gateway = PersonalHistoryGateway(
  listJourneys: () async => Result.success([_journey]),
  listQuickCityVisits: () async => const Result.success([]),
  listDestinations: (_) async => const Result.success([_destination]),
  createQuickVisitJourney:
      ({required cityIds, required idempotencyKey}) async =>
          const Result.success('unused'),
  convertLegacyQuickVisitsToJourney:
      ({required cityIds, required idempotencyKey}) async =>
          const Result.success('unused'),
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
      }) async => const Result.success('unused'),
  createDetailedVisitsBulk:
      ({required rows, required idempotencyKey}) async =>
          const Result.success(['unused']),
  createManualVisit:
      ({
        required title,
        required period,
        required destinations,
        required idempotencyKey,
      }) async => const Result.success('unused'),
  updateManualVisit:
      ({
        required journeyId,
        required title,
        required period,
        required destinations,
        required idempotencyKey,
      }) async => const Result.success('unused'),
  importConfirmedTripVisit:
      ({required tripId, required stopIds, required idempotencyKey}) async =>
          const Result.success('unused'),
  deleteVisit: (_) async => const Result.success(true),
  listStops: (_) async => const Result.success([]),
  listStopAttendance: (_) async => const Result.success([]),
);

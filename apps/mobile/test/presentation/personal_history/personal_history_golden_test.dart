import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/personal_history_screen.dart';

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
          theme: lightTheme,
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
}

void _noop() {}

Future<void> _loadSuitFonts() async {
  final loader =
      FontLoader('SUIT')
        ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Medium.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Bold.ttf'));
  await loader.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(_loadFontFile(materialIconsFontPath));
  await icons.load();
}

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
  listDestinations: (_) async => const Result.success([_destination]),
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

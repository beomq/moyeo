import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/personal_history/confirm_trip_visit_screen.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_controller.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_screen.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_state.dart';
import 'package:moyeo/presentation/personal_history/legacy_quick_visit_organizer_screen.dart';
import 'package:moyeo/presentation/personal_history/manual_visit_screen.dart';
import 'package:moyeo/presentation/personal_history/past_travel_mode_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/personal_history_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:moyeo/presentation/personal_history/quick_visit_screen.dart';

import '../global_trip/picker_catalog.dart';

void main() {
  testWidgets('조회 실패: 방문 기록에서 서버 주소를 숨기고 다시 읽는다', (tester) async {
    var reads = 0;
    await _pump(
      tester,
      gateway: _gateway(
        quickVisits: () async {
          if (++reads == 1) {
            return Result.failure(
              Exception('ClientException: Failed host lookup: api.example.invalid'),
            );
          }
          return const Result.success([]);
        },
      ),
      child: const PersonalHistoryScreen(),
    );
    expect(find.textContaining('example.invalid'), findsNothing);
    expect(find.textContaining('방문 기록을 불러오지 못했어요'), findsOneWidget);
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('아직 방문 기록이 없어요'), findsOneWidget);
  });

  test('연속된 도시만 나라 이름을 생략하고 다른 나라를 거쳐 돌아오면 다시 붙인다', () {
    const row = DetailedVisitDraftRow(
      id: 1,
      destinations: [
        PersonalHistoryDestinationSelection(
          countryIso2: 'VN',
          countryName: '베트남',
          cityName: '다낭',
        ),
        PersonalHistoryDestinationSelection(
          countryIso2: 'VN',
          countryName: '베트남',
          rawLabel: '호이안',
        ),
        PersonalHistoryDestinationSelection(
          countryIso2: 'TH',
          countryName: '태국',
        ),
        PersonalHistoryDestinationSelection(
          countryIso2: 'VN',
          countryName: '베트남',
          cityName: '하노이',
        ),
      ],
    );
    expect(row.destinationLabel, '베트남 · 다낭 · 호이안 · 태국 · 베트남 · 하노이');
  });

  for (final (period, label) in [
    (PersonalVisitPeriod.year(startYear: 2024, endYear: 2024), '2024'),
    (
      PersonalVisitPeriod.month(
        startMonth: DateTime(2024, 3),
        endMonth: DateTime(2024, 3),
      ),
      '2024.03',
    ),
    (_dayPeriod, '2026.06.01 - 2026.06.07'),
  ]) {
    testWidgets('기록한 단위에서 같은 기간은 한 번만 표시한다 · $label', (tester) async {
      await _pump(
        tester,
        gateway: _gateway(
          journeys: () async => Result.success([_journey(period: period)]),
          destinations: (_) async => const Result.success([_destination]),
        ),
        child: PersonalHistoryScreen(onAddManual: () {}),
      );
      expect(find.text(label), findsOneWidget);
    });
  }

  test(
    'country and literal identities survive picker conversion across countries',
    () {
      const saved = [
        PersonalHistoryDestinationSelection(
          countryIso2: 'JP',
          countryName: '일본',
        ),
        PersonalHistoryDestinationSelection(
          countryIso2: 'JP',
          countryName: '일본',
          rawLabel: '#country',
        ),
        PersonalHistoryDestinationSelection(
          countryIso2: 'KR',
          countryName: '대한민국',
          rawLabel: '#country',
        ),
        PersonalHistoryDestinationSelection(
          countryIso2: 'JP',
          countryName: '일본',
          rawLabel: 'old-id',
        ),
        PersonalHistoryDestinationSelection(
          countryIso2: 'JP',
          countryName: '일본',
          cityId: 'old-id',
          cityName: '도쿄',
        ),
        PersonalHistoryDestinationSelection(
          countryIso2: 'JP',
          countryName: '일본',
          rawLabel: '도쿄',
        ),
      ];
      final choices = saved.map((item) => item.toPickerSelection()).toList();
      expect(choices[4].key, 'old-id');
      expect(choices.toSet(), hasLength(saved.length));
      expect(choices.map((item) => item.key).toSet(), hasLength(saved.length));
      final restored =
          choices.map(PersonalHistoryDestinationSelection.fromPicker).toList();
      expect(
        restored.map((item) => item.identity).toSet(),
        hasLength(saved.length),
      );
      expect(restored.map((item) => item.toInput().toRpcJson()), [
        {'country_iso2': 'JP'},
        {'country_iso2': 'JP', 'raw_label': '#country'},
        {'country_iso2': 'KR', 'raw_label': '#country'},
        {'country_iso2': 'JP', 'raw_label': 'old-id'},
        {'country_iso2': 'JP', 'city_id': 'old-id'},
        {'country_iso2': 'JP', 'raw_label': '도쿄'},
      ]);
    },
  );

  testWidgets(
    'literal #country survives removal of only the country and manual save',
    (tester) async {
      final writes = <List<PersonalVisitDestinationInput>>[];
      await _pump(
        tester,
        catalog: PickerCatalog(),
        gateway: _gateway(
          lookup: (_) async => Result.success(_journey(period: _dayPeriod)),
          destinations:
              (_) async => Result.success([
                for (final (id, name) in [
                  (null, null),
                  ('old-id', '도쿄'),
                  (null, 'old-id'),
                ])
                  PersonalVisitDestination.fromJson({
                    'id': 'row-$name',
                    'journey_id': 'journey',
                    'country_iso2': 'JP',
                    'city_id_snapshot': id,
                    'city_name': name,
                    'timezone': 'Asia/Tokyo',
                    'visit_kind': 'visited',
                  }),
              ]),
          update: ({
            required journeyId,
            required title,
            required period,
            required destinations,
            required idempotencyKey,
          }) async {
            expect(journeyId, 'journey');
            expect(title, isNull);
            writes.add(destinations);
            return Result.success(journeyId);
          },
        ),
        child: ManualVisitScreen(
          journeyId: 'journey',
          onPickDestinations:
              (context, current) => Navigator.of(
                context,
              ).push<List<GlobalDestinationSelection>>(
                MaterialPageRoute(
                  builder:
                      (_) => GlobalCityPickerScreen(initialSelections: current),
                ),
              ),
        ),
      );
      await tester.tap(find.text('목적지 수정 · 3개'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('다른 방식으로 목적지 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('도시 직접 입력'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('manual-city-label')),
        '#country',
      );
      await tester.pump();
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();
      expect(find.text('선택한 도시 4곳 추가'), findsOneWidget);
      await tester.tap(find.byKey(const Key('city-picker-submit')));
      await tester.pumpAndSettle();
      expect(find.text('일본 · #country'), findsOneWidget);
      expect(find.text('일본'), findsOneWidget);
      await tester.ensureVisible(find.text('목적지 수정 · 4개'));
      await tester.tap(find.text('목적지 수정 · 4개'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('일본 · JP ×'));
      await tester.pump();
      expect(find.text('일본 · JP ×'), findsNothing);
      expect(find.text('#country · JP ×'), findsOneWidget);
      await tester.tap(find.byKey(const Key('city-picker-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('방문 기록 저장'));
      await tester.pumpAndSettle();
      expect(writes.single.map((row) => row.toRpcJson()), [
        {'country_iso2': 'JP', 'city_id': 'old-id', 'timezone': 'Asia/Tokyo'},
        {'country_iso2': 'JP', 'raw_label': 'old-id', 'timezone': 'Asia/Tokyo'},
        {'country_iso2': 'JP', 'raw_label': '#country'},
      ]);
    },
  );

  testWidgets('literal city ID does not trigger a catalog duplicate warning', (
    tester,
  ) async {
    var creates = 0;
    await _pump(
      tester,
      gateway: _gateway(
        journeys: () async => Result.success([_journey(period: _dayPeriod)]),
        destinations: (_) async => const Result.success([_destination]),
        create: ({
          required title,
          required period,
          required destinations,
          required idempotencyKey,
        }) async {
          creates++;
          expect(destinations.single.toRpcJson(), {
            'country_iso2': 'IT',
            'raw_label': 'milan',
          });
          return const Result.success('created');
        },
      ),
      child: ManualVisitScreen(
        onPickDestinations:
            (_, _) async => const [
              GlobalDestinationSelection.unresolved(
                countryIso2: 'IT',
                countryName: '이탈리아',
                rawLabel: 'milan',
              ),
            ],
      ),
    );
    await tester.tap(find.text('목적지 선택'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ManualVisitScreen)),
    );
    container.read(manualVisitControllerProvider.notifier)
      ..setStartInput('2026-06-01')
      ..setEndInput('2026-06-07');
    await tester.pump();
    await tester.tap(find.text('방문 기록 저장'));
    await tester.pumpAndSettle();
    expect(
      container.read(manualVisitControllerProvider).status,
      ManualVisitSaveStatus.success,
    );
    expect(creates, 1);
  });

  test(
    'country-only history preserves a saved zone without assigning new ones',
    () {
      const saved = PersonalHistoryDestinationSelection(
        countryIso2: 'JP',
        countryName: '일본',
        timezone: 'Asia/Tokyo',
      );
      const fresh = GlobalDestinationSelection.countryOnly(
        countryIso2: 'JP',
        countryName: '일본',
      );
      final restored = saved.toPickerSelection();
      expect(restored.key, fresh.key);
      expect(
        PersonalHistoryDestinationSelection.fromPicker(
          fresh,
        ).toInput().toRpcJson(),
        {'country_iso2': 'JP'},
      );
      expect(
        PersonalHistoryDestinationSelection.fromPicker(
          restored,
        ).toInput().toRpcJson(),
        {'country_iso2': 'JP', 'timezone': 'Asia/Tokyo'},
      );
    },
  );

  for (final originalTitle in <String?>['初夏の旅 · 도쿄와 유후인', null]) {
    testWidgets(
      'unchanged history edit retains saved IDs, order and raw names: $originalTitle',
      (tester) async {
        PersonalVisitDestination saved(String? id, String? name) =>
            PersonalVisitDestination(
              id: 'row-$name',
              journeyId: 'journey',
              sourceStopId: null,
              destinationId: null,
              countryIso2: 'JP',
              admin1Code: null,
              cityId: id,
              cityName: name,
              latitude: null,
              longitude: null,
              timezone: 'Asia/Tokyo',
              visitKind: PersonalVisitKind.visited,
              localStartDate: null,
              localEndDate: null,
            );
        final existing = [
          saved('old-tokyo', '도쿄'),
          saved('retired', '유후인'),
          saved(null, '옛 마을'),
          saved(null, null),
        ];
        List<PersonalVisitDestinationInput>? written;
        final lookups = <String>[];
        final updates = <(String, String?)>[];
        final catalog = PickerCatalog();
        await _pump(
          tester,
          catalog: catalog,
          gateway: _gateway(
            journeys:
                () async => fail('editing a single ID must not scan history'),
            lookup: (id) async {
              lookups.add(id);
              return Result.success(
                _journey(period: _dayPeriod, title: originalTitle),
              );
            },
            destinations: (id) async {
              expect(id, 'journey');
              return Result.success(existing);
            },
            update: ({
              required journeyId,
              required title,
              required period,
              required destinations,
              required idempotencyKey,
            }) async {
              updates.add((journeyId, title));
              written = destinations;
              return Result.success(journeyId);
            },
          ),
          child: ManualVisitScreen(
            journeyId: 'journey',
            onPickDestinations:
                (context, current) => Navigator.of(
                  context,
                ).push<List<GlobalDestinationSelection>>(
                  MaterialPageRoute(
                    builder:
                        (_) =>
                            GlobalCityPickerScreen(initialSelections: current),
                  ),
                ),
          ),
        );
        await tester.ensureVisible(find.text('목적지 수정 · 4개'));
        await tester.tap(find.text('목적지 수정 · 4개'));
        await tester.pumpAndSettle();
        expect(lookups, ['journey']);
        expect(find.text('도쿄'), findsOneWidget);
        expect(
          tester.widget<Checkbox>(find.byType(Checkbox).first).value,
          isFalse,
          reason: 'The saved ID is not the live Tokyo ID.',
        );
        expect(find.text('유후인 · JP ×'), findsOneWidget);
        expect(
          tester
              .widgetList<Text>(find.byType(Text))
              .map((text) => text.data)
              .whereType<String>()
              .where((text) => text.endsWith(' · JP ×')),
          ['도쿄 · JP ×', '유후인 · JP ×', '옛 마을 · JP ×', '일본 · JP ×'],
        );
        await tester.tap(find.byKey(const Key('city-picker-submit')));
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ManualVisitScreen)),
        );
        await tester.tap(find.text('방문 기록 저장'));
        await tester.pumpAndSettle();
        expect(
          container.read(manualVisitControllerProvider).status,
          ManualVisitSaveStatus.success,
        );
        expect(written!.map((row) => row.cityId), [
          'old-tokyo',
          'retired',
          null,
          null,
        ]);
        expect(written!.map((row) => row.rawLabel), [null, null, '옛 마을', null]);
        expect(updates, [('journey', originalTitle)]);
        expect(written!.last.toRpcJson(), {
          'country_iso2': 'JP',
          'timezone': 'Asia/Tokyo',
        });
        expect(written!.map((row) => row.timezone), everyElement('Asia/Tokyo'));
      },
    );
  }
  testWidgets(
    'manual entry selects multiple destinations and rejects reversed period',
    (tester) async {
      var createCalls = 0;
      await _pump(
        tester,
        gateway: _gateway(
          create: ({
            required title,
            required period,
            required destinations,
            required idempotencyKey,
          }) async {
            createCalls++;
            expect(title, isNull);
            expect(destinations, hasLength(2));
            return const Result.success('created');
          },
        ),
        child: ManualVisitScreen(
          onPickDestinations:
              (_, _) async => [
                GlobalDestinationSelection.catalog(_milan),
                const GlobalDestinationSelection.countryOnly(
                  countryIso2: 'CH',
                  countryName: 'Switzerland',
                ),
              ],
        ),
      );

      await tester.tap(find.text('목적지 선택'));
      await tester.pumpAndSettle();
      expect(find.text('IT · Milan'), findsOneWidget);
      expect(find.text('Switzerland'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ManualVisitScreen)),
      );
      container
          .read(manualVisitControllerProvider.notifier)
          .setStartInput('2026-06-07');
      container
          .read(manualVisitControllerProvider.notifier)
          .setEndInput('2026-06-01');
      await tester.pump();
      await tester.tap(find.text('방문 기록 저장'));
      await tester.pump();
      expect(find.text('종료 기간은 시작 기간보다 빠를 수 없어요.'), findsOneWidget);
      final formState = container.read(manualVisitControllerProvider);
      expect(formState.precision, PersonalVisitDatePrecision.day);
      expect(formState.startInput, '2026-06-07');
      expect(formState.endInput, '2026-06-01');
      expect(formState.validationMessage, '종료 기간은 시작 기간보다 빠를 수 없어요.');
      expect(createCalls, 0);

      container
          .read(manualVisitControllerProvider.notifier)
          .setEndInput('2026-06-09');
      await tester.pump();
      await tester.tap(find.text('방문 기록 저장'));
      await tester.pumpAndSettle();
      expect(createCalls, 1);
    },
  );

  testWidgets(
    'new detailed entry requires picker dates and does not offer unknown',
    (tester) async {
      await _pump(
        tester,
        gateway: _gateway(),
        child: ManualVisitScreen(onPickDestinations: (_, _) async => const []),
      );
      await tester.tap(find.text('월'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ManualVisitScreen)),
      );
      expect(
        container.read(manualVisitControllerProvider).precision,
        PersonalVisitDatePrecision.month,
      );
      expect(find.textContaining('날짜 정보 없음'), findsNothing);
      expect(find.byKey(const ValueKey('visit-start')), findsOneWidget);
      expect(find.byKey(const ValueKey('visit-end')), findsOneWidget);
    },
  );

  testWidgets(
    'duplicate warning appears only for a matching candidate and requires add anyway',
    (tester) async {
      var creates = 0;
      final journey = _journey(period: _dayPeriod);
      await _pump(
        tester,
        gateway: _gateway(
          journeys: () async => Result.success([journey]),
          destinations: (_) async => Result.success([_destination]),
          create: ({
            required title,
            required period,
            required destinations,
            required idempotencyKey,
          }) async {
            creates++;
            return const Result.success('new-id');
          },
        ),
        child: ManualVisitScreen(
          onPickDestinations:
              (_, _) async => [GlobalDestinationSelection.catalog(_milan)],
        ),
      );
      await tester.tap(find.text('목적지 선택'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ManualVisitScreen)),
      );
      container
          .read(manualVisitControllerProvider.notifier)
          .setStartInput('2026-06-01');
      container
          .read(manualVisitControllerProvider.notifier)
          .setEndInput('2026-06-07');
      await tester.pump();
      await container.read(manualVisitControllerProvider.notifier).save();
      await tester.pumpAndSettle();
      expect(
        container.read(manualVisitControllerProvider).status,
        ManualVisitSaveStatus.duplicate,
      );
      expect(creates, 0);

      await container
          .read(manualVisitControllerProvider.notifier)
          .save(addAnyway: true);
      await tester.pumpAndSettle();
      expect(creates, 1);
    },
  );

  testWidgets('imported history stays read only but can be deleted', (
    tester,
  ) async {
    var deleted = false;
    await _pump(
      tester,
      gateway: _gateway(
        lookup:
            (_) async =>
                Result.success(_journey(period: _dayPeriod, imported: true)),
        destinations: (_) async => Result.success([_destination]),
        delete: (_) async {
          deleted = true;
          return const Result.success(true);
        },
      ),
      child: const ManualVisitScreen(journeyId: 'journey'),
    );
    expect(find.text('가져온 기록은 읽기 전용이에요'), findsOneWidget);
    expect(find.text('방문 기록 저장'), findsNothing);
    expect(find.text('목적지 수정 · 1개'), findsNothing);

    await tester.tap(find.byTooltip('방문 기록 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(deleted, isTrue);
  });

  testWidgets(
    'trip import requires explicit attending selection and excludes transit/planned',
    (tester) async {
      List<String>? importedStops;
      await _pump(
        tester,
        gateway: _gateway(
          stops:
              (_) async => Result.success([
                _stop('visited', id: 'milan'),
                _stop('visited', id: 'london'),
                _stop('transit', id: 'airport'),
              ]),
          attendance:
              (stopId) async => Result.success([
                _attendance(
                  stopId,
                  userId: 'me',
                  status: stopId == 'london' ? 'planned' : 'attending',
                ),
              ]),
          importer: ({
            required tripId,
            required stopIds,
            required idempotencyKey,
          }) async {
            importedStops = stopIds;
            return const Result.success('imported');
          },
        ),
        child: const ConfirmTripVisitScreen(tripId: 'trip'),
      );

      expect(find.text('0개 방문지 가져오기'), findsOneWidget);
      final checkboxes =
          tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
      expect(checkboxes.where((box) => box.onChanged != null), hasLength(1));
      expect(find.text('경유 구간은 가져올 수 없어요'), findsOneWidget);
      expect(find.text('내 참석 상태가 확인되지 않았어요'), findsOneWidget);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      await tester.tap(find.text('1개 방문지 가져오기'));
      await tester.pumpAndSettle();
      expect(importedStops, ['milan']);
    },
  );

  testWidgets('import denial preserves the idempotency key for a retry', (
    tester,
  ) async {
    final keys = <String>[];
    await _pump(
      tester,
      gateway: _gateway(
        stops: (_) async => Result.success([_stop('visited', id: 'milan')]),
        attendance:
            (stopId) async => Result.success([
              _attendance(stopId, userId: 'me', status: 'attending'),
            ]),
        importer: ({
          required tripId,
          required stopIds,
          required idempotencyKey,
        }) async {
          keys.add(idempotencyKey);
          return Result.failure(Exception('권한이 없어요'));
        },
      ),
      child: const ConfirmTripVisitScreen(tripId: 'trip'),
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('1개 방문지 가져오기'));
    await tester.pumpAndSettle();
    expect(find.text('권한이 없어요'), findsOneWidget);
    await tester.tap(find.text('1개 방문지 가져오기'));
    await tester.pumpAndSettle();
    expect(keys, hasLength(2));
    expect(keys[0], keys[1]);
  });

  testWidgets(
    'detailed dates open a calendar instead of accepting typed text',
    (tester) async {
      await _pump(
        tester,
        gateway: _gateway(),
        child: ManualVisitScreen(onPickDestinations: (_, _) async => const []),
      );
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byKey(const ValueKey('visit-start')));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
    },
  );

  testWidgets('month precision opens dedicated year then month selectors', (
    tester,
  ) async {
    await _pump(
      tester,
      gateway: _gateway(),
      child: ManualVisitScreen(onPickDestinations: (_, _) async => const []),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ManualVisitScreen)),
    );
    container
        .read(manualVisitControllerProvider.notifier)
        .setPrecision(PersonalVisitDatePrecision.month);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('visit-start')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('visit-year-picker')), findsOneWidget);
    final now = DateTime.now();
    await tester.tap(find.text('${now.year}년').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('visit-month-picker')), findsOneWidget);
    await tester.tap(find.text('${now.month}월'));
    await tester.pumpAndSettle();
    expect(
      container.read(manualVisitControllerProvider).startInput,
      '${now.year}-${now.month.toString().padLeft(2, '0')}',
    );
  });

  testWidgets('past travel mode chooser routes quick and detailed explicitly', (
    tester,
  ) async {
    var selected = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: PastTravelModeScreen(
          onQuick: () => selected = 'quick',
          onDetailed: () => selected = 'detailed',
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('past-mode-quick')));
    expect(selected, 'quick');
    await tester.tap(find.byKey(const ValueKey('past-mode-detailed')));
    expect(selected, 'detailed');
  });

  testWidgets('quick entry groups selected canonical cities into one journey', (
    tester,
  ) async {
    List<String>? savedCityIds;
    await _pump(
      tester,
      gateway: _gateway(
        createQuickJourney: ({
          required cityIds,
          required idempotencyKey,
        }) async {
          savedCityIds = cityIds;
          return const Result.success('quick-journey');
        },
      ),
      child: QuickVisitScreen(
        onPickDestinations:
            (_, _) async => [
              GlobalDestinationSelection.catalog(_milan),
              GlobalDestinationSelection.catalog(_osaka),
              const GlobalDestinationSelection.countryOnly(
                countryIso2: 'CH',
                countryName: 'Switzerland',
              ),
            ],
      ),
    );
    final save = find.widgetWithText(ElevatedButton, '1개 여행으로 저장');
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
    await tester.tap(find.text('도시 선택'));
    await tester.pumpAndSettle();
    expect(tester.widget<ElevatedButton>(save).onPressed, isNotNull);
    expect(find.text('IT · Milan'), findsOneWidget);
    expect(find.text('JP · Osaka'), findsOneWidget);
    expect(find.text('Switzerland'), findsNothing);
    expect(find.byTooltip('방문 횟수 늘리기'), findsNothing);
    expect(find.textContaining('날짜는 나중에 추가'), findsOneWidget);
    await tester.tap(find.text('1개 여행으로 저장'));
    await tester.pumpAndSettle();
    expect(savedCityIds, ['milan', 'osaka']);
  });

  testWidgets('quick journey retry reuses one idempotency key', (tester) async {
    final keys = <String>[];
    await _pump(
      tester,
      gateway: _gateway(
        createQuickJourney: ({
          required cityIds,
          required idempotencyKey,
        }) async {
          keys.add(idempotencyKey);
          return Result.failure(Exception('다시 시도해 주세요'));
        },
      ),
      child: QuickVisitScreen(
        onPickDestinations:
            (_, _) async => [GlobalDestinationSelection.catalog(_milan)],
      ),
    );
    await tester.tap(find.text('도시 선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1개 여행으로 저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1개 여행으로 저장'));
    await tester.pumpAndSettle();
    expect(keys, hasLength(2));
    expect(keys.first, keys.last);
  });

  testWidgets(
    'legacy organizer moves one occurrence per selected city and shows remaining',
    (tester) async {
      List<String>? convertedCityIds;
      await _pump(
        tester,
        gateway: _gateway(
          quickVisits: () async => Result.success([_quickVisit, _osakaQuick]),
          organizeLegacy: ({required cityIds, required idempotencyKey}) async {
            convertedCityIds = cityIds;
            return const Result.success('organized');
          },
        ),
        child: const LegacyQuickVisitOrganizerScreen(),
      );

      expect(find.text('3회 남음'), findsOneWidget);
      final organize = find.widgetWithText(
        ElevatedButton,
        '선택한 도시를 1개 여행으로 정리',
      );
      expect(tester.widget<ElevatedButton>(organize).onPressed, isNull);
      await tester.tap(find.text('Milan'));
      await tester.pump();
      expect(tester.widget<ElevatedButton>(organize).onPressed, isNotNull);
      expect(find.text('1회 선택 · 정리 후 2회 남음'), findsOneWidget);
      expect(find.text('2회 남음'), findsOneWidget);
      await tester.tap(find.text('선택한 도시를 1개 여행으로 정리'));
      await tester.pumpAndSettle();
      expect(convertedCityIds, ['milan']);
    },
  );

  testWidgets('legacy organizer retry preserves its idempotency key', (
    tester,
  ) async {
    final keys = <String>[];
    await _pump(
      tester,
      gateway: _gateway(
        quickVisits: () async => Result.success([_quickVisit]),
        organizeLegacy: ({required cityIds, required idempotencyKey}) async {
          keys.add(idempotencyKey);
          return Result.failure(Exception('retry'));
        },
      ),
      child: const LegacyQuickVisitOrganizerScreen(),
    );
    await tester.tap(find.text('Milan'));
    await tester.pump();
    await tester.tap(find.text('선택한 도시를 1개 여행으로 정리'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('선택한 도시를 1개 여행으로 정리'));
    await tester.pumpAndSettle();
    expect(keys, hasLength(2));
    expect(keys.first, keys.last);
  });

  testWidgets(
    'quick history is editable and can enter atomic date conversion',
    (tester) async {
      final quick = _quickVisit;
      PersonalQuickCityVisit? opened;
      await _pump(
        tester,
        gateway: _gateway(quickVisits: () async => Result.success([quick])),
        child: PersonalHistoryScreen(
          onOpenQuickVisit: (value) => opened = value,
        ),
      );
      expect(find.text('빠른 기록 · 3회 · 날짜 없음'), findsOneWidget);
      await tester.tap(find.text('Milan'));
      expect(opened, same(quick));

      String? convertedCity;
      await _pump(
        tester,
        gateway: _gateway(
          convertQuick: ({
            required cityId,
            required title,
            required period,
            required idempotencyKey,
          }) async {
            convertedCity = cityId;
            return const Result.success('converted');
          },
        ),
        child: ManualVisitScreen(quickVisit: quick),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ManualVisitScreen)),
      );
      container.read(manualVisitControllerProvider.notifier)
        ..setStartInput('2024-02-29')
        ..setEndInput('2024-02-29');
      await tester.pump();
      await tester.tap(find.text('상세 여행으로 전환'));
      await tester.pumpAndSettle();
      expect(convertedCity, 'milan');
    },
  );

  testWidgets(
    'unknown-date journey adds dates through ordinary edit and keeps its ID',
    (tester) async {
      String? updatedJourneyId;
      final unknownJourney = _journey(
        period: const PersonalVisitPeriod.unknown(),
      );
      await _pump(
        tester,
        gateway: _gateway(
          lookup: (_) async => Result.success(unknownJourney),
          destinations: (_) async => const Result.success([_destination]),
          update: ({
            required journeyId,
            required title,
            required period,
            required destinations,
            required idempotencyKey,
          }) async {
            updatedJourneyId = journeyId;
            expect(period.precision, PersonalVisitDatePrecision.day);
            return Result.success(journeyId);
          },
        ),
        child: const ManualVisitScreen(journeyId: 'journey'),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ManualVisitScreen)),
      );
      final controller = container.read(manualVisitControllerProvider.notifier);
      controller
        ..setPrecision(PersonalVisitDatePrecision.day)
        ..setStartInput('2024-03-01')
        ..setEndInput('2024-03-04');

      expect(await controller.save(), isTrue);
      expect(updatedJourneyId, 'journey');
    },
  );

  testWidgets(
    'detailed bulk entry sends multiple independently dated journeys once',
    (tester) async {
      var pickerCall = 0;
      List<PersonalDetailedVisitInput>? savedRows;
      await _pump(
        tester,
        gateway: _gateway(
          detailedBulk: ({required rows, required idempotencyKey}) async {
            savedRows = rows;
            return const Result.success(['first', 'second']);
          },
        ),
        child: DetailedVisitBulkScreen(
          onPickDestinations: (_, _) async {
            pickerCall++;
            return pickerCall == 1
                ? [GlobalDestinationSelection.catalog(_milan)]
                : [GlobalDestinationSelection.catalog(_osaka)];
          },
        ),
      );
      await tester.tap(find.text('상세 여행 행 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('상세 여행 행 추가'));
      await tester.pumpAndSettle();
      expect(find.text('상세 여행 1'), findsOneWidget);
      expect(find.text('상세 여행 2'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DetailedVisitBulkScreen)),
      );
      final controller = container.read(
        detailedVisitBulkControllerProvider.notifier,
      );
      controller
        ..setPeriodPart(0, start: true, value: DateTime(2024, 2, 29))
        ..setPeriodPart(0, start: false, value: DateTime(2024, 3, 2))
        ..setPrecision(1, PersonalVisitDatePrecision.month)
        ..setPeriodPart(1, start: true, value: DateTime(2023, 6))
        ..setPeriodPart(1, start: false, value: DateTime(2023, 7));
      expect(await controller.save(), isTrue);
      expect(savedRows, hasLength(2));
      expect(savedRows![0].period.startDateParameter, '2024-02-29');
      expect(savedRows![0].period.endDateParameter, '2024-03-02');
      expect(savedRows![0].destinations.single.cityId, 'milan');
      expect(savedRows![1].period.startDateParameter, '2023-06-01');
      expect(savedRows![1].period.endDateParameter, '2023-07-31');
      expect(savedRows![1].destinations.single.cityId, 'osaka');
    },
  );

  testWidgets('detailed bulk retry preserves its idempotency key', (
    tester,
  ) async {
    final keys = <String>[];
    await _pump(
      tester,
      gateway: _gateway(
        detailedBulk: ({required rows, required idempotencyKey}) async {
          keys.add(idempotencyKey);
          return Result.failure(Exception('retry'));
        },
      ),
      child: DetailedVisitBulkScreen(
        onPickDestinations:
            (_, _) async => [GlobalDestinationSelection.catalog(_milan)],
      ),
    );
    await tester.tap(find.text('상세 여행 행 추가'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DetailedVisitBulkScreen)),
    );
    final controller = container.read(
      detailedVisitBulkControllerProvider.notifier,
    );
    controller
      ..setPeriodPart(0, start: true, value: DateTime(2024, 1, 1))
      ..setPeriodPart(0, start: false, value: DateTime(2024, 1, 2));
    expect(await controller.save(), isFalse);
    expect(await controller.save(), isFalse);
    expect(keys, hasLength(2));
    expect(keys.first, keys.last);
  });

  test(
    'pending edit lookup cannot write after account generation changes',
    () async {
      final lookupStarted = Completer<void>();
      final lookupResult =
          Completer<Result<PersonalVisitJourney?, Exception>>();
      final accountGeneration = StateProvider<int>((ref) => 1);
      final container = ProviderContainer(
        overrides: [
          personalHistoryGatewayProvider.overrideWithValue(
            _gateway(
              lookup: (_) {
                lookupStarted.complete();
                return lookupResult.future;
              },
            ),
          ),
          personalHistoryAccountKeyProvider.overrideWith(
            (ref) => ref.watch(accountGeneration),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        manualVisitControllerProvider,
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      final pending = container
          .read(manualVisitControllerProvider.notifier)
          .initialize(null, journeyId: 'journey');
      await lookupStarted.future;
      container.read(accountGeneration.notifier).state = 2;
      expect(container.read(manualVisitControllerProvider).journey, isNull);

      lookupResult.complete(
        Result.success(_journey(period: _dayPeriod, imported: true)),
      );
      await pending;

      expect(container.read(manualVisitControllerProvider).journey, isNull);
      expect(
        container.read(manualVisitControllerProvider).status,
        ManualVisitSaveStatus.idle,
      );
    },
  );
}

Future<void> _pump(
  WidgetTester tester, {
  PickerCatalog? catalog,
  required PersonalHistoryGateway gateway,
  required Widget child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (catalog != null) ...[
          currentWorkspaceViewerProvider.overrideWithValue(null),
          globalTripGatewayProvider.overrideWithValue(catalog),
        ],
        personalHistoryGatewayProvider.overrideWithValue(gateway),
        personalHistoryAccountKeyProvider.overrideWithValue('test-account'),
        personalHistoryViewerIdProvider.overrideWithValue('me'),
      ],
      child: MaterialApp(theme: lightTheme, home: child),
    ),
  );
  await tester.pumpAndSettle();
}

PersonalHistoryGateway _gateway({
  Future<Result<PersonalVisitJourney?, Exception>> Function(String)? lookup,
  Future<Result<List<PersonalVisitJourney>, Exception>> Function()? journeys,
  Future<Result<List<PersonalQuickCityVisit>, Exception>> Function()?
  quickVisits,
  Future<Result<List<PersonalVisitDestination>, Exception>> Function(String)?
  destinations,
  QuickJourneyWriter? createQuickJourney,
  QuickJourneyWriter? organizeLegacy,
  QuickVisitWriter? addQuick,
  QuickVisitCountWriter? setQuick,
  QuickVisitConverter? convertQuick,
  DetailedVisitBulkWriter? detailedBulk,
  JourneyWriter? create,
  JourneyUpdater? update,
  TripVisitImporter? importer,
  Future<Result<bool, Exception>> Function(String)? delete,
  Future<Result<List<TripStop>, Exception>> Function(String)? stops,
  Future<Result<List<StopAttendance>, Exception>> Function(String)? attendance,
}) => PersonalHistoryGateway(
  getJourney: lookup,
  listJourneys: journeys ?? () async => const Result.success([]),
  listQuickCityVisits: quickVisits ?? () async => const Result.success([]),
  listDestinations: destinations ?? (_) async => const Result.success([]),
  createQuickVisitJourney:
      createQuickJourney ??
      ({required cityIds, required idempotencyKey}) async =>
          const Result.success('quick'),
  convertLegacyQuickVisitsToJourney:
      organizeLegacy ??
      ({required cityIds, required idempotencyKey}) async =>
          const Result.success('organized'),
  addQuickCityVisits:
      addQuick ??
      ({required rows, required idempotencyKey}) async =>
          const Result.success([]),
  setQuickCityVisitCount:
      setQuick ??
      ({required cityId, required count, required idempotencyKey}) async =>
          const Result.success(true),
  convertQuickCityVisit:
      convertQuick ??
      ({
        required cityId,
        required title,
        required period,
        required idempotencyKey,
      }) async => const Result.success('converted'),
  createDetailedVisitsBulk:
      detailedBulk ??
      ({required rows, required idempotencyKey}) async =>
          const Result.success(['detailed']),
  createManualVisit:
      create ??
      ({
        required title,
        required period,
        required destinations,
        required idempotencyKey,
      }) async => const Result.success('created'),
  updateManualVisit:
      update ??
      ({
        required journeyId,
        required title,
        required period,
        required destinations,
        required idempotencyKey,
      }) async => Result.success(journeyId),
  importConfirmedTripVisit:
      importer ??
      ({required tripId, required stopIds, required idempotencyKey}) async =>
          const Result.success('imported'),
  deleteVisit: delete ?? (_) async => const Result.success(true),
  listStops: stops ?? (_) async => const Result.success([]),
  listStopAttendance: attendance ?? (_) async => const Result.success([]),
);

final _dayPeriod = PersonalVisitPeriod.day(
  startDate: DateTime(2026, 6, 1),
  endDate: DateTime(2026, 6, 7),
);

PersonalVisitJourney _journey({
  required PersonalVisitPeriod period,
  bool imported = false,
  String? title,
}) => PersonalVisitJourney(
  id: 'journey',
  sourceTripId: imported ? 'deleted-source' : null,
  title: title,
  period: period,
  isImported: imported,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const _milan = CatalogCity(
  cityId: 'milan',
  countryIso2: 'IT',
  admin1Code: '25',
  admin1Name: 'Lombardy',
  name: 'Milan',
  nameAscii: 'Milan',
  latitude: 45.46,
  longitude: 9.19,
  timezone: 'Europe/Rome',
  population: 1370000,
  personalVisitCount: 0,
  nextAfterPopulation: 1370000,
  nextAfterCityId: 'milan',
);

const _osaka = CatalogCity(
  cityId: 'osaka',
  countryIso2: 'JP',
  admin1Code: '27',
  admin1Name: 'Osaka',
  name: 'Osaka',
  nameAscii: 'Osaka',
  latitude: 34.69,
  longitude: 135.50,
  timezone: 'Asia/Tokyo',
  population: 2750000,
  personalVisitCount: 0,
  nextAfterPopulation: 2750000,
  nextAfterCityId: 'osaka',
);

final _quickVisit = PersonalQuickCityVisit(
  cityId: 'milan',
  countryIso2: 'IT',
  cityName: 'Milan',
  timezone: 'Europe/Rome',
  undatedVisitCount: 3,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

final _osakaQuick = PersonalQuickCityVisit(
  cityId: 'osaka',
  countryIso2: 'JP',
  cityName: 'Osaka',
  timezone: 'Asia/Tokyo',
  undatedVisitCount: 2,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const _destination = PersonalVisitDestination(
  id: 'destination',
  journeyId: 'journey',
  sourceStopId: null,
  destinationId: null,
  countryIso2: 'IT',
  admin1Code: null,
  cityId: 'milan',
  cityName: 'Milan',
  latitude: null,
  longitude: null,
  timezone: 'Europe/Rome',
  visitKind: PersonalVisitKind.visited,
  localStartDate: null,
  localEndDate: null,
);

TripStop _stop(String kind, {required String id}) => TripStop(
  id: id,
  tripId: 'trip',
  destinationId: '$id-destination',
  position: 0,
  localStartDate: '2026-06-01',
  localEndDate: '2026-06-03',
  timezone: 'Europe/Rome',
  visitKind: kind,
  createdBy: 'me',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  destination: DestinationIdentity(
    id: '$id-destination',
    scope: 'trip',
    cityId: id,
    countryIso2: 'IT',
    admin1Code: null,
    admin1Name: null,
    cityName: id,
    latitude: 45,
    longitude: 9,
    timezone: 'Europe/Rome',
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'me',
    confirmedAt: '2026-01-01T00:00:00Z',
  ),
);

StopAttendance _attendance(
  String stopId, {
  required String userId,
  required String status,
}) => StopAttendance(
  stopId: stopId,
  userId: userId,
  status: status,
  joinLocalDate: null,
  joinLocalTime: null,
  leaveLocalDate: null,
  leaveLocalTime: null,
  timezone: null,
  updatedAt: '2026-01-01T00:00:00Z',
);

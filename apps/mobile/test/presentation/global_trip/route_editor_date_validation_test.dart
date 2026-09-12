import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';

import 'fake_global_trip_gateway.dart';

void main() {
  group('route editor stop dates', () {
    testWidgets(
      'keeps the editor open with field errors for invalid date pairs',
      (tester) async {
        final gateway = FakeGlobalTripGateway();
        await gateway.upsertStop(
          stopId: null,
          tripId: 'trip-1',
          destinationId: 'zurich',
          position: 0,
          localStartDate: null,
          localEndDate: null,
          timezone: 'Europe/Zurich',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              globalTripGatewayProvider.overrideWithValue(gateway),
              currentWorkspaceViewerProvider.overrideWithValue(
                const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
              ),
            ],
            child: MaterialApp(
              theme: lightTheme,
              home: const TripRouteEditorScreen(tripId: 'trip-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('구간 수정'));
        await tester.pumpAndSettle();

        final cases = <({String start, String end, String error})>[
          (start: '2026-09-10', end: '', error: '종료일도 입력하거나 두 날짜를 모두 비워 주세요.'),
          (start: '', end: '2026-09-12', error: '시작일도 입력하거나 두 날짜를 모두 비워 주세요.'),
          (
            start: '2026/09/10',
            end: '2026-09-12',
            error: 'YYYY-MM-DD 형식의 올바른 날짜를 입력해 주세요.',
          ),
          (
            start: '2026-02-30',
            end: '2026-03-02',
            error: 'YYYY-MM-DD 형식의 올바른 날짜를 입력해 주세요.',
          ),
        ];

        for (final invalid in cases) {
          await tester.enterText(
            find.byKey(const Key('stop-start-date')),
            invalid.start,
          );
          await tester.enterText(
            find.byKey(const Key('stop-end-date')),
            invalid.end,
          );
          await tester.tap(find.byKey(const Key('save-stop-edit')));
          await tester.pump();

          expect(find.text('구간 수정'), findsOneWidget);
          expect(find.text(invalid.error), findsOneWidget);
          expect(gateway.upsertCalls, 1);
        }

        await tester.tap(find.widgetWithText(OutlinedButton, '날짜 미정'));
        await tester.tap(find.byKey(const Key('save-stop-edit')));
        await tester.pumpAndSettle();

        expect(find.text('구간 수정'), findsNothing);
        expect(gateway.upsertCalls, 2);
        expect(gateway.stops.single.localStartDate, isNull);
        expect(gateway.stops.single.localEndDate, isNull);
      },
    );

    test('rejects invalid dates before calling the gateway', () async {
      final gateway = FakeGlobalTripGateway();
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        tripRouteEditorControllerProvider('trip-1'),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final controller = container.read(
        tripRouteEditorControllerProvider('trip-1').notifier,
      );
      await controller.load();
      final stop = _stop();

      for (final dates in <(String?, String?)>[
        ('2026-09-10', null),
        (null, '2026-09-12'),
        ('2026/09/10', '2026-09-12'),
        ('2026-02-30', '2026-03-02'),
      ]) {
        expect(
          await controller.edit(
            stop: stop,
            startDate: dates.$1,
            endDate: dates.$2,
            timezone: null,
          ),
          isFalse,
        );
      }

      expect(gateway.upsertCalls, 0);
      expect(
        container.read(tripRouteEditorControllerProvider('trip-1')).error,
        isNotNull,
      );
    });

    test(
      'accepts both valid dates or neither and retains overlap behavior',
      () {
        expect(validateStopDates(null, null).isValid, isTrue);
        expect(validateStopDates('2026-09-10', '2026-09-12').isValid, isTrue);
        expect(
          TripRouteEditorState(
            loading: false,
            stops: [
              _stop(id: 'one', startDate: '2026-09-10', endDate: '2026-09-12'),
              _stop(id: 'two', startDate: '2026-09-12', endDate: '2026-09-14'),
            ],
          ).hasOverlap,
          isTrue,
        );
      },
    );
  });
}

TripStop _stop({String id = 'stop-1', String? startDate, String? endDate}) =>
    TripStop(
      id: id,
      tripId: 'trip-1',
      destinationId: 'zurich',
      position: 0,
      localStartDate: startDate,
      localEndDate: endDate,
      timezone: 'Europe/Zurich',
      visitKind: 'visit',
      createdBy: 'user-1',
      createdAt: '2026-01-01T00:00:00Z',
      updatedAt: '2026-01-01T00:00:00Z',
      destination: null,
    );

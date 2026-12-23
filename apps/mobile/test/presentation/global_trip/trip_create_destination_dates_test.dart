import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_controller.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_screen.dart';

import 'fake_global_trip_gateway.dart';

void main() {
  test('keyed dates follow destinations when their order changes', () async {
    final gateway = FakeGlobalTripGateway();
    final container = _container(gateway);
    addTearDown(container.dispose);
    final subscription = container.listen(
      globalTripCreateControllerProvider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    final controller = container.read(
      globalTripCreateControllerProvider.notifier,
    );
    final zurich = GlobalDestinationSelection.catalog(
      gateway.citiesByCountry['CH']!.single,
    );
    final milan = GlobalDestinationSelection.catalog(
      gateway.citiesByCountry['IT']!.single,
    );

    controller.setTitle('Europe');
    controller.setDates(_range(1, 10));
    controller.setDestinations([zurich, milan]);
    controller.setDestinationDates(zurich.key, _range(2, 4));
    controller.setTitle('Europe revised');
    controller.setDestinations([milan, zurich]);
    expect(
      container.read(globalTripCreateControllerProvider).title,
      'Europe revised',
    );

    final result = await controller.submit();

    expect(result.when(success: (_) => true, failure: (_) => false), isTrue);
    expect(gateway.stops, hasLength(2));
    expect(gateway.stops.map((stop) => stop.destinationId), [
      'milan',
      'zurich',
    ]);
    expect(gateway.stops.map((stop) => stop.position), [0, 1]);
    expect(gateway.stops.first.localStartDate, isNull);
    expect(gateway.stops.first.localEndDate, isNull);
    expect(gateway.stops.first.timezone, 'Europe/Rome');
    expect(gateway.stops.last.localStartDate, '2026-06-02');
    expect(gateway.stops.last.localEndDate, '2026-06-04');
    expect(gateway.stops.last.timezone, 'Europe/Zurich');
  });

  test(
    'changing overall dates marks, rather than clips, outside stays',
    () async {
      final gateway = FakeGlobalTripGateway();
      final container = _container(gateway);
      addTearDown(container.dispose);
      final subscription = container.listen(
        globalTripCreateControllerProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final controller = container.read(
        globalTripCreateControllerProvider.notifier,
      );
      final zurich = GlobalDestinationSelection.catalog(
        gateway.citiesByCountry['CH']!.single,
      );

      controller.setTitle('Alps');
      controller.setDates(_range(1, 10));
      controller.setDestinations([zurich]);
      controller.setDestinationDates(zurich.key, _range(1, 4));
      controller.setDates(_range(3, 10));

      final state = container.read(globalTripCreateControllerProvider);
      expect(
        state.destinationDates[zurich.key],
        const DestinationDateRange(
          startDate: '2026-06-01',
          endDate: '2026-06-04',
        ),
      );
      expect(state.invalidDestinationDateKeys, {zurich.key});
      expect(state.canSubmit, isFalse);

      final result = await controller.submit();
      expect(result.when(success: (_) => false, failure: (_) => true), isTrue);
      expect(gateway.createCalls, 0);
      expect(
        container.read(globalTripCreateControllerProvider).error,
        contains('전체 여행 기간을 벗어난'),
      );
    },
  );

  test('concurrent submit does not duplicate trip or stop writes', () async {
    final gateway = FakeGlobalTripGateway();
    final container = _container(gateway);
    addTearDown(container.dispose);
    final subscription = container.listen(
      globalTripCreateControllerProvider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    final controller = container.read(
      globalTripCreateControllerProvider.notifier,
    );
    final zurich = GlobalDestinationSelection.catalog(
      gateway.citiesByCountry['CH']!.single,
    );
    controller.setTitle('Alps');
    controller.setDates(_range(1, 10));
    controller.setDestinations([zurich]);

    final first = controller.submit();
    final overlapping = await controller.submit();
    final completed = await first;

    expect(
      overlapping.when(success: (_) => false, failure: (_) => true),
      isTrue,
    );
    expect(completed.when(success: (_) => true, failure: (_) => false), isTrue);
    expect(gateway.createCalls, 1);
    expect(gateway.upsertCalls, 1);
    expect(gateway.stops, hasLength(1));
  });

  test('dated retry resumes without duplicate stops', () async {
    final gateway = FakeGlobalTripGateway()..failUpsertCallOnce = 2;
    final container = _container(gateway);
    addTearDown(container.dispose);
    final subscription = container.listen(
      globalTripCreateControllerProvider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    final controller = container.read(
      globalTripCreateControllerProvider.notifier,
    );
    final zurich = GlobalDestinationSelection.catalog(
      gateway.citiesByCountry['CH']!.single,
    );
    final milan = GlobalDestinationSelection.catalog(
      gateway.citiesByCountry['IT']!.single,
    );

    controller.setTitle('Europe');
    controller.setDates(_range(1, 10));
    controller.setDestinations([zurich, milan]);
    controller.setDestinationDates(zurich.key, _range(1, 3));
    controller.setDestinationDates(milan.key, _range(4, 8));

    await controller.submit();
    expect(gateway.stops, hasLength(1));
    expect(gateway.stops.single.destinationId, 'zurich');

    final retry = await controller.submit();
    expect(retry.when(success: (_) => true, failure: (_) => false), isTrue);
    expect(gateway.createCalls, 1);
    expect(gateway.stops.map((stop) => stop.destinationId), [
      'zurich',
      'milan',
    ]);
    expect(gateway.stops.map((stop) => stop.localStartDate), [
      '2026-06-01',
      '2026-06-04',
    ]);
  });

  testWidgets(
    'narrow create UI shows invalid stay and bounded repair calendar',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = FakeGlobalTripGateway();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const GlobalTripCreateScreen(),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(GlobalTripCreateScreen)),
      );
      final controller = container.read(
        globalTripCreateControllerProvider.notifier,
      );
      final zurich = GlobalDestinationSelection.catalog(
        gateway.citiesByCountry['CH']!.single,
      );
      controller.setDates(_range(1, 10));
      controller.setDestinations([zurich]);
      controller.setDestinationDates(zurich.key, _range(1, 4));
      controller.setDates(_range(3, 10));
      await tester.pump();

      expect(
        find.byKey(ValueKey('destination-date-error-${zurich.key}')),
        findsOneWidget,
      );
      expect(find.text('2026-06-01 - 2026-06-04'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(
        find.byKey(ValueKey('destination-date-${zurich.key}')),
      );
      await tester.tap(find.byKey(ValueKey('destination-date-${zurich.key}')));
      await tester.pumpAndSettle();

      final picker = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      expect(picker.firstDate, DateTime(2026, 6, 3));
      expect(picker.lastDate, DateTime(2026, 6, 10));
      expect(picker.initialEntryMode, DatePickerEntryMode.calendarOnly);
      expect(tester.takeException(), isNull);
    },
  );
}

ProviderContainer _container(FakeGlobalTripGateway gateway) =>
    ProviderContainer(
      overrides: [
        globalTripGatewayProvider.overrideWithValue(gateway),
        currentWorkspaceViewerProvider.overrideWithValue(null),
      ],
    );

DateTimeRangeValue _range(int startDay, int endDay) =>
    DateTimeRangeValue(DateTime(2026, 6, startDay), DateTime(2026, 6, endDay));

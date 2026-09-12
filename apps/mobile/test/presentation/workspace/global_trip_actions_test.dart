import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/widgets/global_trip_actions.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';

void main() {
  testWidgets('workspace actions open the same trip global features', (tester) async {
    final paths = {
      'trip-route-action': '/trips/trip-1/route',
      'trip-attendance-action': '/trips/trip-1/attendance',
      'trip-visit-import-action': '/trips/trip-1/visits/import',
    };
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: GlobalTripActions(tripId: 'trip-1')),
      ),
      for (final path in paths.values)
        GoRoute(path: path, builder: (_, _) => Scaffold(key: ValueKey(path))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: lightTheme, routerConfig: router));

    for (final entry in paths.entries) {
      router.go('/');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(entry.key)));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(entry.value)), findsOneWidget);
    }
  });

  testWidgets('legacy settings retain CHF and cannot silently relabel currency', (tester) async {
    await tester.pumpWidget(ProviderScope(child: MaterialApp(
      theme: lightTheme,
      home: Consumer(builder: (context, ref, _) => Scaffold(
        body: TextButton(
          onPressed: () => showWorkspaceSettingsDialog(context, ref, _workspace, true),
          child: const Text('설정'),
        ),
      )),
    )));
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextFormField>(
      find.byKey(const ValueKey('workspace-base-currency')),
    );
    expect(field.initialValue, 'CHF');
    final input = tester.widget<TextField>(find.descendant(
      of: find.byKey(const ValueKey('workspace-base-currency')),
      matching: find.byType(TextField),
    ));
    expect(input.readOnly, isTrue);
    expect(find.byKey(const ValueKey('workspace-currency-review')), findsOneWidget);
  });
}

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-1', title: '유럽 여행',
    startDate: '2026-09-01', endDate: '2026-09-10',
    description: '', baseCurrency: 'CHF',
  ),
  members: [], places: [], schedules: [], expenses: [], photos: [],
  scheduleVotes: [], shoppingItems: [],
);

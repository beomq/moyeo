import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../tool/profile_support/fixture.dart';
import '../shopping/purchase_fixture.dart' show loadFonts;

void main() {
  setUpAll(loadFonts);
  testWidgets('visited nonempty board cannot fetch for the next generation until opened', (tester) async {
    final server = (await tester.runAsync(() async => ProfileFixture()))!;
    addTearDown(server.dispose);
    final generation = StateProvider((_) => 1);
    await http.runWithClient(() async {
      final box = ProviderContainer(overrides: [
        currentUserProvider.overrideWithValue(const User(
          id: profileViewer, appMetadata: {}, userMetadata: {},
          aud: 'authenticated', createdAt: '2026-12-20',
        )),
        currentWorkspaceViewerProvider.overrideWith((ref) =>
          WorkspaceViewerIdentity(userId: profileViewer, generation: ref.watch(generation))),
        workspaceCacheStoreProvider.overrideWithValue(server.cache),
        scheduleSetupStoreProvider.overrideWith((_) async => server.cache),
      ]);
      addTearDown(box.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(container: box,
        child: MaterialApp(theme: lightTheme, home: const TripWorkspaceScreen(tripId: profileTrip))));
      await tester.pumpAndSettle();
      Future<void> visit(String label) async {
        await tester.tap(find.descendant(of: find.byType(WorkspaceTabBar), matching: find.text(label)));
        await tester.pumpAndSettle();
      }
      (int, int) counts() => (server.calls['rpc/trip_settlement_snapshot'] ?? 0,
          server.calls['rpc/trip_expense_page'] ?? 0);
      expect(counts(), (0, 0));
      await visit('경비');
      expect(find.text('받을 금액: ₩20,000'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(counts(), (1, 1));
      await visit('위시리스트');
      box.read(generation.notifier).state++;
      await tester.pumpAndSettle();
      expect(find.byType(TripExpensesTab, skipOffstage: false), findsNothing);
      expect(counts(), (1, 1), reason: 'hidden board must release the prior generation');
      await visit('경비');
      expect(counts(), (2, 2));
      expect(find.text('받을 금액: ₩20,000'), findsOneWidget);
      expect(server.rejected, 0);
    }, () => server);
  });
}

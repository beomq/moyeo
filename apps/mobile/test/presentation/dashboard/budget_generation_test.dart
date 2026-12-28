import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/public_expense_totals.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../../tool/profile_support/fixture.dart';

class _HeldPage extends ProfileFixture {
  final release = Completer<void>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await super.send(request);
    if (request.url.pathSegments.last == 'trip_expense_page') {
      await release.future;
    }
    return response;
  }

  (int, int) get reads => (
    calls['rpc/trip_settlement_snapshot'] ?? 0,
    calls['rpc/trip_expense_page'] ?? 0,
  );
}

void main() {
  testWidgets('open budget page cannot read for B or the returning A', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 874);
    addTearDown(tester.view.reset);
    final server = (await tester.runAsync(() async => _HeldPage()))!;
    addTearDown(server.dispose);
    final session = StateProvider(
      (_) =>
          const WorkspaceViewerIdentity(userId: profileViewer, generation: 1),
    );
    await http.runWithClient(() async {
      final box = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => ref.watch(session),
          ),
          currentUserProvider.overrideWith(
            (ref) => User(
              id: ref.watch(session).userId,
              appMetadata: const {},
              userMetadata: const {},
              aud: 'authenticated',
              createdAt: '2026-07-16',
            ),
          ),
          workspaceCacheStoreProvider.overrideWithValue(server.cache),
          scheduleSetupStoreProvider.overrideWith((_) async => server.cache),
        ],
      );
      addTearDown(box.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: box,
          child: MaterialApp(
            theme: lightTheme,
            home: const TripWorkspaceScreen(tripId: profileTrip),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(server.reads, (0, 0));
      final button = find.text('공금 예산 현황 보기');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(server.reads, (1, 1));
      final reads = <(int, int)>[];
      for (final (id, generation) in [
        ('00000000-0000-4000-8000-000000000004', 2),
        (profileViewer, 3),
      ]) {
        box.read(session.notifier).state = WorkspaceViewerIdentity(
          userId: id,
          generation: generation,
        );
        await tester.pumpAndSettle();
        reads.add(server.reads);
        expect(find.textContaining('걷은 공금', findRichText: true), findsNothing);
      }
      server.release.complete();
      await tester.pumpAndSettle();
      expect([...reads, server.reads], [(1, 1), (1, 1), (1, 1)]);
      expect(box.read(publicExpenseTotalsProvider(profileTrip)), isNull);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(server.reads, (2, 2));
      expect(server.rejected, 0);
      expect(tester.takeException(), isNull);
    }, () => server);
  });
}

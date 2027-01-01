import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/widgets/add_schedule_dialog.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

const _refused = '일정을 등록하지 못했어요. 잠시 후 다시 시도해 주세요.';

void main() {
  for (final day in ['2026-03-07', 'wishlist']) {
    testWidgets('등록 중에는 한 번만 보내고 거절 뒤에는 수정한 값으로 재시도한다: $day', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final repository = _Writer();
      sl.registerSingleton<TripRepository>(repository);
      addTearDown(sl.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
            ),
            currentUserTripWorkspaceProvider.overrideWith(_Workspace.new),
          ],
          child: MaterialApp(
            theme: lightTheme,
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(day == 'wishlist' ? 1.35 : 1),
                  ),
                  child: child!,
                ),
            home: Scaffold(
              body: AddScheduleDialog(tripId: 'trip', initialDay: day),
            ),
          ),
        ),
      );
      final title = find.byType(TextField).first;
      final memo = find.byType(TextField).last;
      final submit = find.text('등록 완료');
      await tester.enterText(title, '첫 일정');
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(repository.writes, hasLength(1));
      expect(repository.writes.single.title, '첫 일정');
      expect(
        tester.widget<FilledButton>(find.bySubtype<FilledButton>()).onPressed,
        isNull,
      );
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();

      repository.reply.complete(Result.failure(Exception('등록 거절')));
      await tester.pumpAndSettle();
      expect(find.text(_refused), findsOneWidget);
      expect(find.textContaining('등록 거절'), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      const revised = '서울숲에서 오래된 친구들과 저녁 식사 후 한강 산책을 하는 일정';
      await tester.enterText(title, revised);
      await tester.enterText(memo, '새 메모');
      repository.reply = Completer();
      await tester.tap(submit);
      await tester.pump();
      expect(repository.writes, hasLength(2));
      expect(repository.writes.last, (
        title: revised,
        memo: '새 메모',
        status: day == 'wishlist' ? 'wishlist' : 'confirmed',
      ));
      repository.reply.complete(Result.failure(Exception('재시도 거절')));
      await tester.pumpAndSettle();
      expect(find.text(_refused), findsOneWidget);
      expect(find.textContaining('재시도 거절'), findsNothing);
    });
  }
}

class _Writer implements TripRepository {
  final writes = <({String title, String memo, String status})>[];
  var reply = Completer<Result<void, Exception>>();

  @override
  Future<Result<void, Exception>> createSchedule({
    required String scheduleId,
    required String tripId,
    required String title,
    required String description,
    required String startAt,
    required int sortOrder,
    required String status,
    required String? placeId,
  }) {
    writes.add((
      title: title,
      memo: jsonDecode(description)['memo'] as String,
      status: status,
    ));
    return reply.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Workspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) => const TripWorkspaceState.success(
    TripWorkspace(
      trip: Trip(
        id: 'trip',
        title: '서울 여행',
        startDate: '2026-03-07',
        endDate: '2026-03-08',
        description: '',
        baseCurrency: 'KRW',
      ),
      members: [],
      places: [],
      schedules: [],
      photos: [],
      scheduleVotes: [],
      shoppingItems: [],
      expenses: [],
    ),
  );
}

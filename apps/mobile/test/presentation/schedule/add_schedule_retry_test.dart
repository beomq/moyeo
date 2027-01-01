import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import '../../support/lost_answer_server.dart';

void main() {
  for (final lost in ['places', 'schedules']) {
    test('$lost 답을 잃은 일정을 다시 등록해도 하나만 남는다', () async {
      final server = LostAnswerServer(cut: [lost]);
      final client = await server.signedIn('owner');
      addTearDown(client.dispose);
      sl.registerSingleton<TripRepository>(TripRepository(client: client));
      addTearDown(sl.reset);
      final container = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
          ),
          currentUserTripWorkspaceProvider.overrideWith(_Workspace.new),
        ],
      );
      addTearDown(container.dispose);
      final schedules = container.read(
        tripScheduleViewModelProvider('trip').notifier,
      );
      Future<Result<void, Exception>> add({String title = '점심', int order = 1}) =>
          schedules.addSchedule(
            title: title,
            memo: '',
            startAt: '2026-03-07T12:00:00+09:00',
            sortOrder: order,
            status: 'confirmed',
            placeName: '식당',
            placeAddress: '서울',
            placeLat: 37.5,
            placeLng: 127,
            placeCategory: 'food',
          );

      expect(await add(), isA<Failure<void, Exception>>());
      // 그사이 목록이 늘어 순서만 달라져도 같은 일정이다.
      expect(await add(order: 2), isA<Success<void, Exception>>());

      expect(server.rows('places'), hasLength(1));
      expect(
        server.rows('schedules').single['place_id'],
        server.rows('places').single['id'],
      );

      expect(await add(title: '저녁'), isA<Success<void, Exception>>());
      expect(await add(), isA<Success<void, Exception>>());
      expect(server.rows('schedules'), hasLength(3));
      expect(server.rows('places'), hasLength(3));
    });
  }
}

const _workspace = TripWorkspace(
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
);

class _Workspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);

  @override
  Future<Result<TripWorkspace, Exception>> refreshSections(
    Set<WorkspaceSection> requested, {
    bool afterWrite = false,
    bool reuse = false,
  }) async => const Result.success(_workspace);
}

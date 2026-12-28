import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';

void main() {
  test('trip list reloads once the viewer session becomes available', () async {
    // Given a repository that only returns trips for an authenticated viewer
    final repository = _SessionAwareTripRepository();
    final viewer = _MutableViewer();
    final container = ProviderContainer(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repository),
        currentWorkspaceViewerProvider.overrideWith((ref) => viewer.identity),
      ],
    );
    addTearDown(container.dispose);

    // When the screen mounts before the session is restored
    container.listen(tripListViewModelProvider, (_, _) {});
    await _settle();

    expect(
      container.read(tripListViewModelProvider),
      isA<TripListState>().having(
        (state) => state.maybeWhen(
          success: (trips, _, _, _, _, _, _) => trips.length,
          orElse: () => -1,
        ),
        'loaded trips before session',
        anyOf(0, -1),
      ),
    );

    // And the session arrives afterwards
    repository.authenticated = true;
    viewer.signIn(container);
    await _settle();

    // Then the list is refreshed without a manual pull-to-refresh
    expect(
      container
          .read(tripListViewModelProvider)
          .maybeWhen(
            success: (trips, _, _, _, _, _, _) => trips.length,
            orElse: () => -1,
          ),
      1,
    );
  });
}

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _MutableViewer {
  WorkspaceViewerIdentity? identity;

  void signIn(ProviderContainer container) {
    identity = const WorkspaceViewerIdentity(userId: 'user-1', generation: 1);
    container.invalidate(currentWorkspaceViewerProvider);
  }
}

class _SessionAwareTripRepository implements TripRepository {
  bool authenticated = false;

  @override
  Future<Result<List<Trip>, Exception>> listTrips() async {
    if (!authenticated) {
      return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
    }
    return const Result.success([_trip]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _trip = Trip(
  id: 'trip-1',
  title: '기존 여행',
  startDate: '2026-09-01',
  endDate: '2026-09-05',
  description: '',
  baseCurrency: 'KRW',
);

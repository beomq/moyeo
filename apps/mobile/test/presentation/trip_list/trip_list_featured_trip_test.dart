import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() async {
    await sl.reset();
  });

  tearDown(() async {
    await sl.reset();
  });

  test(
    '지난 여행만 있으면 가장 가까운 여행으로 승격하지 않고 모두 지난 여행에 둔다',
    () async {
      sl.registerSingleton<TripRepository>(
        _FixedTripRepository(const [_olderPastTrip, _recentPastTrip]),
      );
      final container = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => const WorkspaceViewerIdentity(
              userId: 'demo-user',
              generation: 1,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final settled = Completer<void>();
      final subscription = container.listen<TripListState>(
        tripListViewModelProvider,
        (_, next) {
          final done = next.maybeWhen(
            success: (_, _, _, _, _, _) => true,
            error: (_) => true,
            orElse: () => false,
          );
          if (done && !settled.isCompleted) settled.complete();
        },
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await settled.future.timeout(const Duration(seconds: 5));

      final state = container.read(tripListViewModelProvider);
      state.when(
        initial: () => fail('여행 목록이 initial 상태에 머물렀습니다.'),
        loading: () => fail('여행 목록이 loading 상태에 머물렀습니다.'),
        error: (message) => fail('여행 목록 로드 실패: $message'),
        success: (trips, mainTrip, upcoming, past, precacheUrls, ongoing) {
          expect(ongoing, isEmpty);
          expect(mainTrip.id, isEmpty);
          expect(upcoming, isEmpty);
          expect(past.map((trip) => trip.id), ['recent-past', 'older-past']);
        },
      );
    },
  );
}

class _FixedTripRepository extends TripRepository {
  _FixedTripRepository(this.trips)
    : super(
        client: SupabaseClient(
          'https://featured-trip.invalid',
          'featured-trip-anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
        currentUserIdReader: () => 'demo-user',
      );

  final List<Trip> trips;

  @override
  Future<Result<List<Trip>, Exception>> listTrips() async =>
      Result.success(trips);
}

const _recentPastTrip = Trip(
  id: 'recent-past',
  title: '지난 도쿄 여행',
  startDate: '2026-07-10',
  endDate: '2026-07-14',
  description: '',
  baseCurrency: 'KRW',
);

const _olderPastTrip = Trip(
  id: 'older-past',
  title: '지난 제주 여행',
  startDate: '2026-06-01',
  endDate: '2026-06-03',
  description: '',
  baseCurrency: 'KRW',
);

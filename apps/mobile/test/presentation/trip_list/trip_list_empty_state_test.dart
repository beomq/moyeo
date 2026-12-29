import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/notification_repository.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_state.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import '../notification/identity_test.dart' show Store, first;

void main() {
  testWidgets('trip badge loads count only until inbox opens', (tester) async {
    final store = Store()..size = 1001;
    sl.registerSingleton<NotificationRepository>(store);
    addTearDown(() => sl.unregister<NotificationRepository>());
    final container = ProviderContainer(overrides: [
      currentUserProvider.overrideWithValue(null),
      currentWorkspaceViewerProvider.overrideWithValue(first),
      profileViewModelProvider.overrideWith(_FixedProfileViewModel.new),
      myPageStatsProvider.overrideWith(_FixedStatsNotifier.new),
      tripListViewModelProvider.overrideWith(_EmptyTripListViewModel.new),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: lightTheme, home: const TripListScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('99+'), findsOneWidget);
    expect(store.counts, 1);
    expect(store.pages, 0);
    expect(container.exists(notificationViewModelProvider), isFalse);
    container.read(notificationViewModelProvider);
    await tester.pump();
    expect(store.pages, 11);
    expect(container.read(notificationViewModelProvider), hasLength(1001));
    final model = container.read(notificationViewModelProvider.notifier);
    store.size = 2;
    await model.loadNotifications();
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    final deletion = model.deleteNotification('0002');
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    store.writes['0002']!.completeError(StateError('missing'));
    await deletion;
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    final read = model.markAsRead('0001');
    store.writes['0001']!.complete();
    await read;
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('first-time user can create a trip from the empty trip list', (
    tester,
  ) async {
    // Given
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1400);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => null),
          notificationUnreadCountProvider.overrideWithValue(0),
          profileViewModelProvider.overrideWith(_FixedProfileViewModel.new),
          myPageStatsProvider.overrideWith(_FixedStatsNotifier.new),
          tripListViewModelProvider.overrideWith(_EmptyTripListViewModel.new),
        ],
        child: MaterialApp(theme: lightTheme, home: const TripListScreen()),
      ),
    );
    await tester.pump();

    // When
    final createAction = find.text('새 여행 만들기');

    // Then
    expect(createAction, findsOneWidget);

    await tester.tap(createAction);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
  });
}

class _EmptyTripListViewModel extends TripListViewModel {
  @override
  TripListState build() =>
      const TripListState.success([], _emptyTrip, [], [], []);

  @override
  Future<Result<List<TripMember>, Exception>> loadTripMembers(String tripId) {
    return Future.value(const Result.success([]));
  }
}

class _FixedProfileViewModel extends ProfileViewModel {
  @override
  ProfileState build() => const ProfileState.initial();
}

class _FixedStatsNotifier extends MyPageStatsNotifier {
  @override
  MyPageStats build() => const MyPageStats();
}

const _emptyTrip = Trip(
  id: '',
  title: '',
  startDate: '',
  endDate: '',
  description: '',
  baseCurrency: 'KRW',
);

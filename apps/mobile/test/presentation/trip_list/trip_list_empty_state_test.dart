import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

void main() {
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
          notificationViewModelProvider.overrideWith(
            _FixedNotificationViewModel.new,
          ),
          profileViewModelProvider.overrideWith(_FixedProfileViewModel.new),
          myPageStatsProvider.overrideWith(_FixedStatsNotifier.new),
          tripListViewModelProvider.overrideWith(_EmptyTripListViewModel.new),
        ],
        child: MaterialApp(theme: lightTheme, home: const TripListScreen()),
      ),
    );
    await tester.pump();

    // When
    final createAction = find.text('여행 만들기');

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

class _FixedNotificationViewModel extends NotificationViewModel {
  @override
  List<NotificationItem> build() => const [];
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

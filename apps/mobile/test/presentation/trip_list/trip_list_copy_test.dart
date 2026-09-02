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
  testWidgets(
    '[RED:approved_navigation_copy_missing] trip list renders approved navigation copy',
    (tester) async {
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
            tripListViewModelProvider.overrideWith(_FixedTripListViewModel.new),
          ],
          child: MaterialApp(theme: lightTheme, home: const TripListScreen()),
        ),
      );
      await tester.pump();

      expect(find.text('여행'), findsOneWidget);
      expect(find.text('마이페이지'), findsOneWidget);
      expect(find.text('나의 여행'), findsOneWidget);
      expect(find.text('진행 중 / 가장 가까운 여행'), findsOneWidget);
      expect(find.text('다가오는 여행 (1)'), findsOneWidget);
      expect(find.text('지난 여행 (1)'), findsOneWidget);
    },
  );
}

class _FixedTripListViewModel extends TripListViewModel {
  @override
  TripListState build() => const TripListState.success(
    [_mainTrip, _upcomingTrip, _pastTrip],
    _mainTrip,
    [_upcomingTrip],
    [_pastTrip],
    [],
  );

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

const _mainTrip = Trip(
  id: 'main',
  title: '진행 중인 여행',
  startDate: '2026-07-20',
  endDate: '2026-07-24',
  description: '',
  baseCurrency: 'KRW',
);

const _upcomingTrip = Trip(
  id: 'upcoming',
  title: '다음 여행',
  startDate: '2026-08-01',
  endDate: '2026-08-03',
  description: '',
  baseCurrency: 'KRW',
);

const _pastTrip = Trip(
  id: 'past',
  title: '지난 여행',
  startDate: '2026-06-01',
  endDate: '2026-06-03',
  description: '',
  baseCurrency: 'KRW',
);

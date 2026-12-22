import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/profile_stats_repository.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_calculator.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_trip_map_locations.dart';

// Keep the historical workspace fixtures as an independent gross-burden oracle.
abstract class WorkspaceStatsFixture implements MyPageStatsRepository {
  Future<Result<List<Trip>, Exception>> listTrips();
  Future<Result<UserProfile, Exception>> getProfile(String userId);
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  });

  T _require<T>(Result<T, Exception> result) => result.when(
    success: (value) => value,
    failure: (error) => throw MyPageStatsCalculationException(
      error.toString().replaceFirst('Exception: ', ''),
    ),
  );

  @override
  Future<ProfileProjection?> load(String viewer, bool Function() isCurrent) async {
    final trips = _require(await listTrips());
    if (!isCurrent()) return null;
    final profile = _require(await getProfile(viewer));
    final base = profile.baseCurrency.trim().toUpperCase();
    if (base.isEmpty) {
      throw const MyPageStatsCalculationException('프로필의 기준 통화를 확인해 주세요.');
    }
    final rows = <ProfileTrip>[];
    for (final trip in trips) {
      if (!isCurrent()) return null;
      final workspace = _require(await getTripWorkspace(trip.id, includePhotos: false));
      rows.add((
        id: trip.id,
        title: workspace.trip.title,
        city: descriptionCity(workspace.trip.description),
        currency: workspace.trip.baseCurrency,
        spending: [
          for (final expense in workspace.expenses)
            (title: expense.title, amount: calculatePersonalBurden(expense: expense, userId: viewer)),
        ],
        companions: [
          for (final member in workspace.members)
            if (member.id != viewer && member.status == 'accepted')
              (id: member.id, name: member.name, avatarUrl: member.avatarUrl),
        ],
      ));
    }
    return (baseCurrency: base, trips: rows);
  }
}

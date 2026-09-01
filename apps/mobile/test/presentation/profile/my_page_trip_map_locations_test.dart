import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_trip_map_locations.dart';

void main() {
  group('resolveMyPageTripMapRegions', () {
    test('uses the trip city instead of an individual place coordinate', () {
      final regions = resolveMyPageTripMapRegions([
        _workspace(
          id: 'tokyo',
          description: '{"country":"일본","city":"도쿄"}',
          places: [_place(id: 'osaka', lat: 34.6937, lng: 135.5022)],
        ),
      ]);

      expect(regions, hasLength(1));
      expect(regions.single.cityName, '도쿄');
      expect(regions.single.center.latitude, closeTo(35.6762, 0.0001));
      expect(regions.single.center.longitude, closeTo(139.6503, 0.0001));
      expect(regions.single.boundaryPoints.length, greaterThan(3));
      expect(regions.single.trips.single.tripId, 'tokyo');
      expect(regions.single.trips.single.title, '여행 tokyo');
    });

    test('aggregates repeated trips into one city travel record', () {
      final regions = resolveMyPageTripMapRegions([
        _workspace(id: 'tokyo-spring', description: '{"city":"도쿄"}'),
        _workspace(id: 'tokyo-winter', description: '{"city":"도쿄"}'),
        _workspace(id: 'new-york', description: '{"city":"뉴욕"}'),
      ]);

      expect(regions, hasLength(2));
      expect(regions.first.cityName, '도쿄');
      expect(regions.first.visitCount, 2);
      expect(regions.first.trips.map((trip) => trip.title), [
        '여행 tokyo-spring',
        '여행 tokyo-winter',
      ]);
      expect(regions.last.cityName, '뉴욕');
      expect(regions.last.visitCount, 1);
    });

    test('does not turn place-only or unknown data into a city record', () {
      final regions = resolveMyPageTripMapRegions([
        _workspace(
          id: 'place-only',
          description: '',
          places: [_place(id: 'osaka', lat: 34.6937, lng: 135.5022)],
        ),
        _workspace(id: 'malformed', description: '{not-json'),
        _workspace(id: 'unknown', description: '{"city":"미지의 도시"}'),
      ]);

      expect(regions, isEmpty);
    });
  });
}

TripWorkspace _workspace({
  required String id,
  required String description,
  List<Place> places = const [],
}) => TripWorkspace(
  trip: Trip(
    id: id,
    title: '여행 $id',
    startDate: '2026-01-01',
    endDate: '2026-01-02',
    description: description,
    baseCurrency: 'KRW',
  ),
  members: const [],
  places: places,
  schedules: const [],
  expenses: const [],
  photos: const [],
  scheduleVotes: const [],
  shoppingItems: const [],
);

Place _place({required String id, required double lat, required double lng}) =>
    Place(
      id: id,
      tripId: 'trip',
      name: id == 'osaka' ? '오사카성' : '테스트 장소',
      address: '',
      lat: lat,
      lng: lng,
      category: '',
      memo: '',
      review: '',
      isWishlist: false,
    );

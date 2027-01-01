import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';

/// 장소를 찾을 때 함께 보낼 수 있는 도시. [day]에 머무는 도시가 있으면 그것만,
/// 없으면 여행의 모든 도시를 가는 순서로 준다. 도시를 읽지 못하면 비어 있다.
final searchCitiesProvider = FutureProvider.autoDispose
    .family<List<String>, ({String tripId, String day})>((ref, key) async {
      final stops = <TripStop>[
        ...(await ref.watch(
          tripStopsProvider(key.tripId),
        )).when(success: (stops) => stops, failure: (_) => const []),
      ]..sort((a, b) => a.position.compareTo(b.position));
      List<String> names(Iterable<TripStop> of) =>
          {
            for (final stop in of)
              if (stop.destination?.cityName?.trim() case final name?
                  when name.isNotEmpty)
                name,
          }.toList();
      final staying = names(
        stops.where((stop) {
          final from = stop.localStartDate, to = stop.localEndDate;
          return from != null &&
              to != null &&
              from.compareTo(key.day) <= 0 &&
              to.compareTo(key.day) >= 0;
        }),
      );
      return staying.isNotEmpty ? staying : names(stops);
    });

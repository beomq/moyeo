import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/destination_provider.dart';
import 'package:moyeo/data/providers/itinerary_provider.dart';

/// Narrow boundary used by the global itinerary UI. Keeping this boundary
/// explicit makes every server failure visible and lets widget tests exercise
/// permission and mutation behavior without replacing Supabase itself.
final class GlobalItineraryGateway {
  const GlobalItineraryGateway({
    required this.listStops,
    required this.listSchedules,
    required this.createSchedule,
    required this.createPlace,
    required this.saveScheduleContext,
    required this.searchGooglePlaces,
    this.getMyPersonalItinerary,
    this.setMyPersonalItinerary,
    required this.listStopAttendance,
    required this.setMyStopAttendance,
    required this.listScheduleAttendance,
    required this.setMyScheduleAttendance,
  });

  final Future<Result<List<TripStop>, Exception>> Function(String tripId)
  listStops;
  final Future<Result<List<GlobalSchedule>, Exception>> Function(String tripId)
  listSchedules;
  final Future<Result<GlobalSchedule, Exception>> Function({
    required String scheduleId,
    required String tripId,
    required String title,
    required String? description,
    required num sortOrder,
    required String status,
    required String? placeId,
    String? stopId,
    String? departureStopId,
    String? arrivalStopId,
    required String? localStartDate,
    required String? localStartTime,
    required String? timezone,
    required String? localEndDate,
    required String? localEndTime,
    required String? endTimezone,
  })
  createSchedule;
  final Future<Result<GlobalPlace, Exception>> Function({
    required String placeId,
    required String tripId,
    required String name,
    required String address,
    required double latitude,
    required double longitude,
    required String category,
    required String memo,
    required String? destinationId,
    required String provider,
    required String providerPlaceId,
  })
  createPlace;
  final Future<Result<GlobalSchedule, Exception>> Function({
    required String scheduleId,
    required String tripId,
    String? stopId,
    String? departureStopId,
    String? arrivalStopId,
    required String? localStartDate,
    required String? localStartTime,
    required String? timezone,
    required String? localEndDate,
    required String? localEndTime,
    required String? endTimezone,
    required String status,
  })
  saveScheduleContext;
  final Future<Result<List<GooglePlaceSearchResult>, Exception>> Function({
    required String query,
    int maxResultCount,
    String searchKind,
    required GoogleSearchContext context,
  })
  searchGooglePlaces;
  final Future<Result<PersonalItineraryPreference?, Exception>> Function(
    String tripId,
  )?
  getMyPersonalItinerary;
  final Future<Result<PersonalItineraryPreference, Exception>> Function({
    required String tripId,
    required String? startDate,
    required String? endDate,
  })?
  setMyPersonalItinerary;
  final Future<Result<List<StopAttendance>, Exception>> Function(String stopId)
  listStopAttendance;
  final Future<Result<StopAttendance, Exception>> Function({
    required String stopId,
    required String status,
    required String? joinLocalDate,
    required String? joinLocalTime,
    required String? leaveLocalDate,
    required String? leaveLocalTime,
    required String? timezone,
  })
  setMyStopAttendance;
  final Future<Result<List<ScheduleAttendance>, Exception>> Function(
    String scheduleId,
  )
  listScheduleAttendance;
  final Future<Result<ScheduleAttendance, Exception>> Function({
    required String scheduleId,
    required String status,
  })
  setMyScheduleAttendance;
}

final globalItineraryGatewayProvider = Provider<GlobalItineraryGateway>((ref) {
  final destinations = ref.watch(destinationProvider);
  final itinerary = ref.watch(itineraryProvider);
  return GlobalItineraryGateway(
    listStops: destinations.listStops,
    listSchedules: itinerary.listSchedules,
    createSchedule: itinerary.createSchedule,
    createPlace: itinerary.createPlace,
    saveScheduleContext: itinerary.saveScheduleContext,
    searchGooglePlaces: itinerary.searchGooglePlaces,
    getMyPersonalItinerary: itinerary.getMyPersonalItinerary,
    setMyPersonalItinerary: itinerary.setMyPersonalItinerary,
    listStopAttendance: itinerary.listStopAttendance,
    setMyStopAttendance: itinerary.setMyStopAttendance,
    listScheduleAttendance: itinerary.listScheduleAttendance,
    setMyScheduleAttendance: itinerary.setMyScheduleAttendance,
  );
});

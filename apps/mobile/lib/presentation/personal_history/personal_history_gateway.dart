import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/destination_provider.dart';
import 'package:moyeo/data/providers/itinerary_provider.dart';
import 'package:moyeo/data/providers/personal_visit_provider.dart';

/// Override this provider in widget tests; production delegates to the three
/// repository boundaries without exposing a user-id argument.
final personalHistoryGatewayProvider = Provider<PersonalHistoryGateway>((ref) {
  final visits = ref.watch(personalVisitRepositoryProvider);
  final destinations = ref.watch(destinationProvider);
  final itinerary = ref.watch(itineraryProvider);
  return PersonalHistoryGateway(
    listJourneys: visits.listJourneys,
    listDestinations: visits.listDestinations,
    createManualVisit: visits.createManualVisit,
    updateManualVisit: visits.updateManualVisit,
    importConfirmedTripVisit: visits.importConfirmedTripVisit,
    deleteVisit: visits.deleteVisit,
    listStops: destinations.listStops,
    listStopAttendance: itinerary.listStopAttendance,
  );
});

typedef JourneyWriter =
    Future<Result<String, Exception>> Function({
      required String? title,
      required PersonalVisitPeriod period,
      required List<PersonalVisitDestinationInput> destinations,
      required String idempotencyKey,
    });

typedef JourneyUpdater =
    Future<Result<String, Exception>> Function({
      required String journeyId,
      required String? title,
      required PersonalVisitPeriod period,
      required List<PersonalVisitDestinationInput> destinations,
      required String idempotencyKey,
    });

typedef TripVisitImporter =
    Future<Result<String, Exception>> Function({
      required String tripId,
      required List<String> stopIds,
      required String idempotencyKey,
    });

class PersonalHistoryGateway {
  const PersonalHistoryGateway({
    required this.listJourneys,
    required this.listDestinations,
    required this.createManualVisit,
    required this.updateManualVisit,
    required this.importConfirmedTripVisit,
    required this.deleteVisit,
    required this.listStops,
    required this.listStopAttendance,
  });

  final Future<Result<List<PersonalVisitJourney>, Exception>> Function()
  listJourneys;
  final Future<Result<List<PersonalVisitDestination>, Exception>> Function(
    String journeyId,
  )
  listDestinations;
  final JourneyWriter createManualVisit;
  final JourneyUpdater updateManualVisit;
  final TripVisitImporter importConfirmedTripVisit;
  final Future<Result<bool, Exception>> Function(String journeyId) deleteVisit;
  final Future<Result<List<TripStop>, Exception>> Function(String tripId)
  listStops;
  final Future<Result<List<StopAttendance>, Exception>> Function(String stopId)
  listStopAttendance;
}

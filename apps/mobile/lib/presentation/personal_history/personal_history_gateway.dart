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
    getJourney: visits.getJourney,
    listJourneys: visits.listJourneys,
    listQuickCityVisits: visits.listQuickCityVisits,
    listDestinations: visits.listDestinations,
    createQuickVisitJourney: visits.createQuickVisitJourney,
    convertLegacyQuickVisitsToJourney: visits.convertLegacyQuickVisitsToJourney,
    addQuickCityVisits: visits.addQuickCityVisits,
    setQuickCityVisitCount: visits.setQuickCityVisitCount,
    convertQuickCityVisit: visits.convertQuickCityVisit,
    createDetailedVisitsBulk: visits.createDetailedVisitsBulk,
    createManualVisit: visits.createManualVisit,
    updateManualVisit: visits.updateManualVisit,
    importConfirmedTripVisit: visits.importConfirmedTripVisit,
    deleteVisit: visits.deleteVisit,
    listStops: destinations.listStops,
    listStopAttendance: itinerary.listStopAttendance,
  );
});

typedef QuickJourneyWriter =
    Future<Result<String, Exception>> Function({
      required List<String> cityIds,
      required String idempotencyKey,
    });

typedef QuickVisitWriter =
    Future<Result<List<PersonalQuickCityVisit>, Exception>> Function({
      required List<PersonalQuickCityVisitInput> rows,
      required String idempotencyKey,
    });

typedef QuickVisitCountWriter =
    Future<Result<bool, Exception>> Function({
      required String cityId,
      required int count,
      required String idempotencyKey,
    });

typedef QuickVisitConverter =
    Future<Result<String, Exception>> Function({
      required String cityId,
      required String? title,
      required PersonalVisitPeriod period,
      required String idempotencyKey,
    });

typedef DetailedVisitBulkWriter =
    Future<Result<List<String>, Exception>> Function({
      required List<PersonalDetailedVisitInput> rows,
      required String idempotencyKey,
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
    this.getJourney,
    required this.listJourneys,
    required this.listQuickCityVisits,
    required this.listDestinations,
    required this.createQuickVisitJourney,
    required this.convertLegacyQuickVisitsToJourney,
    required this.addQuickCityVisits,
    required this.setQuickCityVisitCount,
    required this.convertQuickCityVisit,
    required this.createDetailedVisitsBulk,
    required this.createManualVisit,
    required this.updateManualVisit,
    required this.importConfirmedTripVisit,
    required this.deleteVisit,
    required this.listStops,
    required this.listStopAttendance,
  });

  final Future<Result<PersonalVisitJourney?, Exception>> Function(String)?
  getJourney;
  final Future<Result<List<PersonalVisitJourney>, Exception>> Function()
  listJourneys;
  final Future<Result<List<PersonalQuickCityVisit>, Exception>> Function()
  listQuickCityVisits;
  final Future<Result<List<PersonalVisitDestination>, Exception>> Function(
    String journeyId,
  )
  listDestinations;
  final QuickJourneyWriter createQuickVisitJourney;
  final QuickJourneyWriter convertLegacyQuickVisitsToJourney;
  final QuickVisitWriter addQuickCityVisits;
  final QuickVisitCountWriter setQuickCityVisitCount;
  final QuickVisitConverter convertQuickCityVisit;
  final DetailedVisitBulkWriter createDetailedVisitsBulk;
  final JourneyWriter createManualVisit;
  final JourneyUpdater updateManualVisit;
  final TripVisitImporter importConfirmedTripVisit;
  final Future<Result<bool, Exception>> Function(String journeyId) deleteVisit;
  final Future<Result<List<TripStop>, Exception>> Function(String tripId)
  listStops;
  final Future<Result<List<StopAttendance>, Exception>> Function(String stopId)
  listStopAttendance;
}

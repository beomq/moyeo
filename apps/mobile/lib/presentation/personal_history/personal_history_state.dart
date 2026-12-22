import 'package:flutter/widgets.dart';
import 'package:moyeo/core/util/country_name.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

@immutable
class PersonalHistoryDestinationSelection {
  const PersonalHistoryDestinationSelection({
    required this.countryIso2,
    required this.countryName,
    this.cityId,
    this.cityName,
    this.rawLabel,
    this.timezone,
    this.pickerSelection,
  });

  factory PersonalHistoryDestinationSelection.fromStored(
    PersonalVisitDestination item,
  ) => PersonalHistoryDestinationSelection(
    countryIso2: item.countryIso2,
    countryName: koreanCountryName(item.countryIso2),
    cityId: item.cityId,
    cityName: item.cityId == null ? null : item.cityName,
    rawLabel: item.cityId == null ? item.cityName : null,
    timezone: item.timezone,
  );

  factory PersonalHistoryDestinationSelection.fromPicker(
    GlobalDestinationSelection selection,
  ) => PersonalHistoryDestinationSelection(
    countryIso2: selection.countryIso2,
    countryName: selection.countryName,
    cityId: selection.cityId,
    cityName: selection.cityName,
    rawLabel: selection.rawLabel,
    timezone: selection.timezone,
    pickerSelection: selection,
  );

  final String countryIso2;
  final String countryName;
  final String? cityId;
  final String? cityName;
  final String? rawLabel;
  final String? timezone;
  final GlobalDestinationSelection? pickerSelection;

  String get label =>
      cityName != null
          ? '$countryName · $cityName'
          : rawLabel != null
          ? '$countryName · $rawLabel'
          : countryName;

  PersonalVisitDestinationInput toInput() => PersonalVisitDestinationInput(
    countryIso2: countryIso2,
    cityId: cityId,
    rawLabel: cityId == null ? rawLabel ?? cityName : null,
    timezone: timezone,
  );

  GlobalDestinationSelection toPickerSelection() =>
      pickerSelection ??
      (cityId != null
          ? GlobalDestinationSelection.snapshot(
            countryIso2: countryIso2,
            countryName: countryName,
            cityId: cityId!,
            cityName: cityName,
            timezone: timezone,
          )
          : rawLabel != null || cityName != null
          ? GlobalDestinationSelection.unresolved(
            countryIso2: countryIso2,
            countryName: countryName,
            rawLabel: rawLabel ?? cityName!,
            timezone: timezone,
          )
          : GlobalDestinationSelection.countryOnly(
            countryIso2: countryIso2,
            countryName: countryName,
            timezone: timezone,
          ));

  DestinationSelectionIdentity get identity => toPickerSelection().identity;
}

/// Integration seam for the shared global-trip country/city picker.
///
/// The picker receives the complete ordered selection and returns its updated
/// complete value. Returning null means that the user cancelled.
typedef PersonalHistoryDestinationPicker =
    Future<List<GlobalDestinationSelection>?> Function(
      BuildContext context,
      List<GlobalDestinationSelection> currentSelection,
    );

enum PersonalHistoryLoadStatus { loading, data, error }

@immutable
class PersonalHistoryItem {
  const PersonalHistoryItem({
    required this.journey,
    required this.destinations,
  });
  final PersonalVisitJourney journey;
  final List<PersonalVisitDestination> destinations;
}

@immutable
class PersonalHistoryState {
  const PersonalHistoryState({
    this.status = PersonalHistoryLoadStatus.loading,
    this.items = const [],
    this.quickVisits = const [],
    this.errorMessage,
    this.deletingJourneyId,
  });

  final PersonalHistoryLoadStatus status;
  final List<PersonalHistoryItem> items;
  final List<PersonalQuickCityVisit> quickVisits;
  final String? errorMessage;
  final String? deletingJourneyId;

  PersonalHistoryState copyWith({
    PersonalHistoryLoadStatus? status,
    List<PersonalHistoryItem>? items,
    List<PersonalQuickCityVisit>? quickVisits,
    String? errorMessage,
    String? deletingJourneyId,
    bool clearError = false,
    bool clearDeleting = false,
  }) => PersonalHistoryState(
    status: status ?? this.status,
    items: items ?? this.items,
    quickVisits: quickVisits ?? this.quickVisits,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    deletingJourneyId:
        clearDeleting ? null : deletingJourneyId ?? this.deletingJourneyId,
  );
}

enum ManualVisitSaveStatus {
  idle,
  loading,
  ready,
  saving,
  duplicate,
  success,
  error,
}

@immutable
class ManualVisitState {
  const ManualVisitState({
    this.status = ManualVisitSaveStatus.idle,
    this.journey,
    this.destinations = const [],
    this.loadedDestinations = const [],
    this.precision = PersonalVisitDatePrecision.day,
    this.startInput = '',
    this.endInput = '',
    this.validationMessage,
    this.errorMessage,
    this.duplicate,
  });

  final ManualVisitSaveStatus status;
  final PersonalVisitJourney? journey;
  final List<PersonalHistoryDestinationSelection> destinations;
  final List<PersonalVisitDestination> loadedDestinations;
  final PersonalVisitDatePrecision precision;
  final String startInput;
  final String endInput;
  final String? validationMessage;
  final String? errorMessage;
  final PersonalVisitJourney? duplicate;

  bool get isSubmitting => status == ManualVisitSaveStatus.saving;

  ManualVisitState copyWith({
    ManualVisitSaveStatus? status,
    PersonalVisitJourney? journey,
    List<PersonalHistoryDestinationSelection>? destinations,
    List<PersonalVisitDestination>? loadedDestinations,
    PersonalVisitDatePrecision? precision,
    String? startInput,
    String? endInput,
    String? validationMessage,
    String? errorMessage,
    PersonalVisitJourney? duplicate,
    bool clearValidation = false,
    bool clearError = false,
    bool clearDuplicate = false,
  }) => ManualVisitState(
    status: status ?? this.status,
    journey: journey ?? this.journey,
    destinations: destinations ?? this.destinations,
    loadedDestinations: loadedDestinations ?? this.loadedDestinations,
    precision: precision ?? this.precision,
    startInput: startInput ?? this.startInput,
    endInput: endInput ?? this.endInput,
    validationMessage:
        clearValidation ? null : validationMessage ?? this.validationMessage,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    duplicate: clearDuplicate ? null : duplicate ?? this.duplicate,
  );
}

enum ConfirmTripVisitStatus { loading, ready, saving, success, error }

@immutable
class ConfirmTripStopItem {
  const ConfirmTripStopItem({
    required this.stop,
    required this.isAttending,
    required this.selected,
  });

  final TripStop stop;
  final bool isAttending;
  final bool selected;

  bool get isEligible => stop.visitKind == 'visited' && isAttending;

  ConfirmTripStopItem withSelected(bool value) => ConfirmTripStopItem(
    stop: stop,
    isAttending: isAttending,
    selected: value,
  );
}

@immutable
class ConfirmTripVisitState {
  const ConfirmTripVisitState({
    this.status = ConfirmTripVisitStatus.loading,
    this.stops = const [],
    this.errorMessage,
  });

  final ConfirmTripVisitStatus status;
  final List<ConfirmTripStopItem> stops;
  final String? errorMessage;

  bool get isSubmitting => status == ConfirmTripVisitStatus.saving;
  List<String> get selectedStopIds => stops
      .where((item) => item.isEligible && item.selected)
      .map((item) => item.stop.id)
      .toList(growable: false);
}

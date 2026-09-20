enum PersonalVisitDatePrecision { day, month, year, unknown }

final class PersonalVisitPeriod {
  const PersonalVisitPeriod._({
    required this.precision,
    required this.startDate,
    required this.endDate,
  });

  factory PersonalVisitPeriod.day({
    required DateTime startDate,
    required DateTime endDate,
  }) => PersonalVisitPeriod._(
    precision: PersonalVisitDatePrecision.day,
    startDate: _dateOnly(startDate),
    endDate: _dateOnly(endDate),
  );

  factory PersonalVisitPeriod.month({
    required DateTime startMonth,
    required DateTime endMonth,
  }) => PersonalVisitPeriod._(
    precision: PersonalVisitDatePrecision.month,
    startDate: DateTime(startMonth.year, startMonth.month),
    endDate: DateTime(endMonth.year, endMonth.month + 1, 0),
  );

  factory PersonalVisitPeriod.year({
    required int startYear,
    required int endYear,
  }) => PersonalVisitPeriod._(
    precision: PersonalVisitDatePrecision.year,
    startDate: DateTime(startYear),
    endDate: DateTime(endYear, 12, 31),
  );

  const PersonalVisitPeriod.unknown()
    : precision = PersonalVisitDatePrecision.unknown,
      startDate = null,
      endDate = null;

  factory PersonalVisitPeriod.fromDatabase({
    required String precision,
    required Object? startDate,
    required Object? endDate,
  }) {
    final parsedPrecision = _datePrecision(precision);
    final parsedStart = _optionalDate(startDate);
    final parsedEnd = _optionalDate(endDate);
    if (parsedPrecision == PersonalVisitDatePrecision.unknown) {
      if (parsedStart != null || parsedEnd != null) {
        throw const FormatException('Unknown visit period contains dates');
      }
      return const PersonalVisitPeriod.unknown();
    }
    if (parsedStart == null || parsedEnd == null) {
      throw const FormatException('Dated visit period is missing dates');
    }
    return PersonalVisitPeriod._(
      precision: parsedPrecision,
      startDate: parsedStart,
      endDate: parsedEnd,
    );
  }

  final PersonalVisitDatePrecision precision;
  final DateTime? startDate;
  final DateTime? endDate;

  String? get startDateParameter => _formatOptionalDate(startDate);
  String? get endDateParameter => _formatOptionalDate(endDate);
}

final class PersonalVisitJourney {
  const PersonalVisitJourney({
    required this.id,
    required this.sourceTripId,
    required this.title,
    required this.period,
    required this.isImported,
    required this.createdAt,
    required this.updatedAt,
  });

  factory PersonalVisitJourney.fromJson(Map<String, dynamic> json) {
    final sourceTripId = _optionalString(json['source_trip_id']);
    final destinationRows = _list(json['personal_visit_destinations']);
    final hasSourceStop = destinationRows.any(
      (item) => _optionalString(_map(item)['source_stop_id']) != null,
    );
    return PersonalVisitJourney(
      id: _string(json['id']),
      sourceTripId: sourceTripId,
      title: _optionalString(json['title']),
      period: PersonalVisitPeriod.fromDatabase(
        precision: _string(json['date_precision']),
        startDate: json['start_date'],
        endDate: json['end_date'],
      ),
      isImported: sourceTripId != null || hasSourceStop,
      createdAt: _timestamp(json['created_at']),
      updatedAt: _timestamp(json['updated_at']),
    );
  }

  final String id;
  final String? sourceTripId;
  final String? title;
  final PersonalVisitPeriod period;

  /// True for imported snapshots even after the source trip is deleted.
  final bool isImported;
  final DateTime createdAt;
  final DateTime updatedAt;
}

final class PersonalVisitDestination {
  const PersonalVisitDestination({
    required this.id,
    required this.journeyId,
    required this.sourceStopId,
    required this.destinationId,
    required this.countryIso2,
    required this.admin1Code,
    required this.cityId,
    required this.cityName,
    required this.latitude,
    required this.longitude,
    required this.timezone,
    required this.visitKind,
    required this.localStartDate,
    required this.localEndDate,
  });

  factory PersonalVisitDestination.fromJson(Map<String, dynamic> json) =>
      PersonalVisitDestination(
        id: _string(json['id']),
        journeyId: _string(json['journey_id']),
        sourceStopId: _optionalString(json['source_stop_id']),
        destinationId: _optionalString(json['destination_id']),
        countryIso2: _string(json['country_iso2']),
        admin1Code: _optionalString(json['admin1_code']),
        cityId: _optionalString(json['city_id_snapshot']),
        cityName: _optionalString(json['city_name']),
        latitude: _optionalDouble(json['latitude']),
        longitude: _optionalDouble(json['longitude']),
        timezone: _optionalString(json['timezone']),
        visitKind: _visitKind(_string(json['visit_kind'])),
        localStartDate: _optionalDate(json['local_start_date']),
        localEndDate: _optionalDate(json['local_end_date']),
      );

  final String id;
  final String journeyId;
  final String? sourceStopId;
  final String? destinationId;
  final String countryIso2;
  final String? admin1Code;
  final String? cityId;
  final String? cityName;
  final double? latitude;
  final double? longitude;
  final String? timezone;
  final PersonalVisitKind visitKind;
  final DateTime? localStartDate;
  final DateTime? localEndDate;
}

enum PersonalVisitKind { visited, transit }

final class PersonalVisitDestinationInput {
  const PersonalVisitDestinationInput({
    required this.countryIso2,
    this.cityId,
    this.rawLabel,
    this.timezone,
  });

  final String countryIso2;
  final String? cityId;
  final String? rawLabel;
  final String? timezone;

  Map<String, Object> toRpcJson() => {
    'country_iso2': countryIso2,
    if (cityId != null) 'city_id': cityId!,
    if (rawLabel != null) 'raw_label': rawLabel!,
    if (timezone != null) 'timezone': timezone!,
  };
}

final class PersonalDetailedVisitInput {
  const PersonalDetailedVisitInput({
    required this.title,
    required this.period,
    required this.destinations,
  });

  final String? title;
  final PersonalVisitPeriod period;
  final List<PersonalVisitDestinationInput> destinations;

  Map<String, Object?> toRpcJson() => {
    'title': title,
    'date_precision': period.precision.name,
    'start_date': period.startDateParameter,
    'end_date': period.endDateParameter,
    'destinations': destinations
        .map((destination) => destination.toRpcJson())
        .toList(growable: false),
  };
}

final class PersonalQuickCityVisit {
  const PersonalQuickCityVisit({
    required this.cityId,
    required this.countryIso2,
    required this.cityName,
    required this.timezone,
    required this.undatedVisitCount,
    required this.createdAt,
    required this.updatedAt,
  });

  factory PersonalQuickCityVisit.fromJson(Map<String, dynamic> json) =>
      PersonalQuickCityVisit(
        cityId: _string(json['city_id']),
        countryIso2: _string(json['country_iso2']),
        cityName: _string(json['city_name']),
        timezone: _optionalString(json['timezone']),
        undatedVisitCount: _integer(json['undated_visit_count']),
        createdAt: _timestamp(json['created_at']),
        updatedAt: _timestamp(json['updated_at']),
      );

  final String cityId;
  final String countryIso2;
  final String cityName;
  final String? timezone;
  final int undatedVisitCount;
  final DateTime createdAt;
  final DateTime updatedAt;
}

final class PersonalQuickCityVisitInput {
  const PersonalQuickCityVisitInput({
    required this.cityId,
    required this.visitCount,
  });

  final String cityId;
  final int visitCount;

  Map<String, Object> toRpcJson() => {
    'city_id': cityId,
    'visit_count': visitCount,
  };
}

final class PersonalVisitSummary {
  const PersonalVisitSummary({
    required this.journeyCount,
    required this.countries,
    required this.cities,
  });

  factory PersonalVisitSummary.fromJson(Map<String, dynamic> json) =>
      PersonalVisitSummary(
        journeyCount: _integer(json['journeyCount']),
        countries: _list(json['countries'])
            .map((item) => PersonalVisitCountrySummary.fromJson(_map(item)))
            .toList(growable: false),
        cities: _list(json['cities'])
            .map((item) => PersonalVisitCitySummary.fromJson(_map(item)))
            .toList(growable: false),
      );

  final int journeyCount;
  final List<PersonalVisitCountrySummary> countries;
  final List<PersonalVisitCitySummary> cities;
}

final class PersonalVisitCountrySummary {
  const PersonalVisitCountrySummary({
    required this.countryIso2,
    required this.visitCount,
    this.detailedJourneyCount = 0,
    this.hasLegacyQuickVisits = false,
  });

  factory PersonalVisitCountrySummary.fromJson(Map<String, dynamic> json) {
    final visitCount = _integer(json['visitCount']);
    return PersonalVisitCountrySummary(
      countryIso2: _string(json['countryIso2']),
      visitCount: visitCount,
      detailedJourneyCount:
          json['detailedJourneyCount'] == null
              ? visitCount
              : _integer(json['detailedJourneyCount']),
      hasLegacyQuickVisits: json['hasLegacyQuickVisits'] == true,
    );
  }

  final String countryIso2;
  final int visitCount;
  final int detailedJourneyCount;
  final bool hasLegacyQuickVisits;
}

final class PersonalVisitCitySummary {
  const PersonalVisitCitySummary({
    required this.cityId,
    required this.countryIso2,
    required this.visitCount,
    this.cityName,
    this.latitude,
    this.longitude,
  });

  factory PersonalVisitCitySummary.fromJson(Map<String, dynamic> json) =>
      PersonalVisitCitySummary(
        cityId: _string(json['cityId']),
        countryIso2: _string(json['countryIso2']),
        cityName: _optionalString(json['cityName']),
        latitude: _optionalDouble(json['latitude']),
        longitude: _optionalDouble(json['longitude']),
        visitCount: _integer(json['visitCount']),
      );

  final String cityId;
  final String countryIso2;
  final String? cityName;
  final double? latitude;
  final double? longitude;
  final int visitCount;
}

PersonalVisitDatePrecision _datePrecision(String value) => switch (value) {
  'day' => PersonalVisitDatePrecision.day,
  'month' => PersonalVisitDatePrecision.month,
  'year' => PersonalVisitDatePrecision.year,
  'unknown' => PersonalVisitDatePrecision.unknown,
  _ => throw FormatException('Unknown personal visit date precision: $value'),
};

PersonalVisitKind _visitKind(String value) => switch (value) {
  'visited' => PersonalVisitKind.visited,
  'transit' => PersonalVisitKind.transit,
  _ => throw FormatException('Unknown personal visit kind: $value'),
};

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime? _optionalDate(Object? value) {
  if (value == null) return null;
  final parsed = DateTime.tryParse(_string(value));
  if (parsed == null) throw FormatException('Invalid date: $value');
  return _dateOnly(parsed);
}

DateTime _timestamp(Object? value) {
  final parsed = DateTime.tryParse(_string(value));
  if (parsed == null) throw FormatException('Invalid timestamp: $value');
  return parsed;
}

String? _formatOptionalDate(DateTime? value) {
  if (value == null) return null;
  String twoDigits(int part) => part.toString().padLeft(2, '0');
  return '${value.year.toString().padLeft(4, '0')}-${twoDigits(value.month)}-${twoDigits(value.day)}';
}

String _string(Object? value) {
  if (value is! String) throw FormatException('Expected string, got $value');
  return value;
}

String? _optionalString(Object? value) => value == null ? null : _string(value);

int _integer(Object? value) {
  if (value is int) return value;
  throw FormatException('Expected integer, got $value');
}

double? _optionalDouble(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Expected number, got $value');
}

List<dynamic> _list(Object? value) {
  if (value is List<dynamic>) return value;
  throw FormatException('Expected list, got $value');
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw FormatException('Expected object, got $value');
}

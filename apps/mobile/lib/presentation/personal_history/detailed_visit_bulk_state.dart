import 'package:flutter/foundation.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';

@immutable
class DetailedVisitDraftRow {
  const DetailedVisitDraftRow({
    required this.id,
    required this.destinations,
    this.precision = PersonalVisitDatePrecision.day,
    this.startInput = '',
    this.endInput = '',
  });

  final int id;
  final List<PersonalHistoryDestinationSelection> destinations;
  final PersonalVisitDatePrecision precision;
  final String startInput;
  final String endInput;

  String get destinationLabel {
    final labels = <String>[];
    String? previousCountry;
    for (final item in destinations) {
      final city = item.cityName ?? item.rawLabel;
      if (previousCountry == item.countryIso2 && city != null) {
        labels.add(city);
      } else {
        labels.add(item.label);
      }
      previousCountry = item.countryIso2;
    }
    return labels.join(' · ');
  }

  DetailedVisitDraftRow copyWith({
    List<PersonalHistoryDestinationSelection>? destinations,
    PersonalVisitDatePrecision? precision,
    String? startInput,
    String? endInput,
  }) => DetailedVisitDraftRow(
    id: id,
    destinations: destinations ?? this.destinations,
    precision: precision ?? this.precision,
    startInput: startInput ?? this.startInput,
    endInput: endInput ?? this.endInput,
  );
}

enum DetailedVisitBulkStatus { ready, saving, success, error }

@immutable
class DetailedVisitBulkState {
  const DetailedVisitBulkState({
    this.status = DetailedVisitBulkStatus.ready,
    this.rows = const [],
    this.validationMessage,
    this.errorMessage,
  });

  final DetailedVisitBulkStatus status;
  final List<DetailedVisitDraftRow> rows;
  final String? validationMessage;
  final String? errorMessage;

  bool get isSubmitting => status == DetailedVisitBulkStatus.saving;

  DetailedVisitBulkState copyWith({
    DetailedVisitBulkStatus? status,
    List<DetailedVisitDraftRow>? rows,
    String? validationMessage,
    String? errorMessage,
    bool clearMessages = false,
  }) => DetailedVisitBulkState(
    status: status ?? this.status,
    rows: rows ?? this.rows,
    validationMessage:
        clearMessages ? null : validationMessage ?? this.validationMessage,
    errorMessage: clearMessages ? null : errorMessage ?? this.errorMessage,
  );
}

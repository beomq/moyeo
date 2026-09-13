import 'package:flutter/foundation.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';

@immutable
class QuickVisitDraftRow {
  const QuickVisitDraftRow({required this.destination, this.visitCount = 1});

  final PersonalHistoryDestinationSelection destination;
  final int visitCount;

  QuickVisitDraftRow copyWith({int? visitCount}) => QuickVisitDraftRow(
    destination: destination,
    visitCount: visitCount ?? this.visitCount,
  );
}

enum QuickVisitSaveStatus { ready, saving, success, error }

@immutable
class QuickVisitState {
  const QuickVisitState({
    this.status = QuickVisitSaveStatus.ready,
    this.rows = const [],
    this.editing,
    this.validationMessage,
    this.errorMessage,
  });

  final QuickVisitSaveStatus status;
  final List<QuickVisitDraftRow> rows;
  final PersonalQuickCityVisit? editing;
  final String? validationMessage;
  final String? errorMessage;

  bool get isSubmitting => status == QuickVisitSaveStatus.saving;

  QuickVisitState copyWith({
    QuickVisitSaveStatus? status,
    List<QuickVisitDraftRow>? rows,
    PersonalQuickCityVisit? editing,
    String? validationMessage,
    String? errorMessage,
    bool clearMessages = false,
  }) => QuickVisitState(
    status: status ?? this.status,
    rows: rows ?? this.rows,
    editing: editing ?? this.editing,
    validationMessage:
        clearMessages ? null : validationMessage ?? this.validationMessage,
    errorMessage: clearMessages ? null : errorMessage ?? this.errorMessage,
  );
}

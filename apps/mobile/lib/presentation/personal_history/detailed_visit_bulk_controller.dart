import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_state.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:uuid/uuid.dart';

final detailedVisitBulkControllerProvider = AutoDisposeNotifierProvider<
  DetailedVisitBulkController,
  DetailedVisitBulkState
>(DetailedVisitBulkController.new);

class DetailedVisitBulkController
    extends AutoDisposeNotifier<DetailedVisitBulkState> {
  static const _uuid = Uuid();
  String _idempotencyKey = _uuid.v4();
  var _nextId = 0;
  var _active = true;

  @override
  DetailedVisitBulkState build() {
    ref.watch(personalHistoryAccountKeyProvider);
    ref.onDispose(() => _active = false);
    return const DetailedVisitBulkState();
  }

  void addJourney(List<PersonalHistoryDestinationSelection> destinations) {
    if (state.isSubmitting || destinations.isEmpty) return;
    state = state.copyWith(
      rows: [
        ...state.rows,
        DetailedVisitDraftRow(
          id: _nextId++,
          destinations: List.unmodifiable(destinations),
        ),
      ],
      clearMessages: true,
    );
  }

  void setDestinations(
    int id,
    List<PersonalHistoryDestinationSelection> destinations,
  ) {
    if (state.isSubmitting || destinations.isEmpty) return;
    _replace(
      id,
      (row) => row.copyWith(destinations: List.unmodifiable(destinations)),
    );
  }

  void remove(int id) {
    if (state.isSubmitting) return;
    state = state.copyWith(
      rows: state.rows.where((row) => row.id != id).toList(growable: false),
      clearMessages: true,
    );
  }

  void setPrecision(int id, PersonalVisitDatePrecision precision) {
    if (state.isSubmitting || precision == PersonalVisitDatePrecision.unknown) {
      return;
    }
    _replace(
      id,
      (row) => row.copyWith(precision: precision, startInput: '', endInput: ''),
    );
  }

  void setPeriodPart(int id, {required bool start, required DateTime value}) {
    if (state.isSubmitting) return;
    _replace(id, (row) {
      final formatted = switch (row.precision) {
        PersonalVisitDatePrecision.day => _day(value),
        PersonalVisitDatePrecision.month =>
          '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}',
        PersonalVisitDatePrecision.year => value.year.toString(),
        PersonalVisitDatePrecision.unknown => '',
      };
      return start
          ? row.copyWith(startInput: formatted)
          : row.copyWith(endInput: formatted);
    });
  }

  Future<bool> save() async {
    if (!_active || state.isSubmitting) return false;
    if (state.rows.isEmpty) {
      state = state.copyWith(validationMessage: '상세 여행을 하나 이상 추가해 주세요.');
      return false;
    }
    late List<PersonalDetailedVisitInput> inputs;
    try {
      inputs = state.rows
          .map(
            (row) => PersonalDetailedVisitInput(
              title: null,
              period: _period(row),
              destinations:
                  row.destinations.map((item) => item.toInput()).toList(),
            ),
          )
          .toList(growable: false);
    } on FormatException catch (error) {
      state = state.copyWith(
        status: DetailedVisitBulkStatus.error,
        validationMessage: error.message.toString(),
      );
      return false;
    }

    state = state.copyWith(
      status: DetailedVisitBulkStatus.saving,
      clearMessages: true,
    );
    final result = await ref
        .read(personalHistoryGatewayProvider)
        .createDetailedVisitsBulk(
          rows: inputs,
          idempotencyKey: _idempotencyKey,
        );
    if (!_active) return false;
    var saved = false;
    result.when(
      success: (_) {
        saved = true;
        _idempotencyKey = _uuid.v4();
        state = state.copyWith(
          status: DetailedVisitBulkStatus.success,
          clearMessages: true,
        );
        ref.invalidate(personalHistoryControllerProvider);
      },
      failure:
          (error) =>
              state = state.copyWith(
                status: DetailedVisitBulkStatus.error,
                errorMessage: error.toString().replaceFirst('Exception: ', ''),
              ),
    );
    return saved;
  }

  void _replace(
    int id,
    DetailedVisitDraftRow Function(DetailedVisitDraftRow row) update,
  ) {
    state = state.copyWith(
      rows: state.rows
          .map((row) => row.id == id ? update(row) : row)
          .toList(growable: false),
      clearMessages: true,
    );
  }
}

PersonalVisitPeriod _period(DetailedVisitDraftRow row) {
  if (row.startInput.isEmpty || row.endInput.isEmpty) {
    throw const FormatException('각 여행의 시작과 종료 기간을 선택해 주세요.');
  }
  final period = switch (row.precision) {
    PersonalVisitDatePrecision.day => PersonalVisitPeriod.day(
      startDate: _strictDay(row.startInput),
      endDate: _strictDay(row.endInput),
    ),
    PersonalVisitDatePrecision.month => PersonalVisitPeriod.month(
      startMonth: _strictMonth(row.startInput),
      endMonth: _strictMonth(row.endInput),
    ),
    PersonalVisitDatePrecision.year => PersonalVisitPeriod.year(
      startYear: int.parse(row.startInput),
      endYear: int.parse(row.endInput),
    ),
    PersonalVisitDatePrecision.unknown =>
      throw const FormatException('상세 여행에는 날짜가 필요해요.'),
  };
  if (period.endDate!.isBefore(period.startDate!)) {
    throw const FormatException('종료 기간은 시작 기간보다 빠를 수 없어요.');
  }
  final now = DateTime.now();
  final isFuture = switch (row.precision) {
    PersonalVisitDatePrecision.day => period.endDate!.isAfter(
      DateTime(now.year, now.month, now.day),
    ),
    PersonalVisitDatePrecision.month => DateTime(
      period.endDate!.year,
      period.endDate!.month,
    ).isAfter(DateTime(now.year, now.month)),
    PersonalVisitDatePrecision.year => period.endDate!.year > now.year,
    PersonalVisitDatePrecision.unknown => true,
  };
  if (isFuture) {
    throw const FormatException('미래 기간은 과거 여행에 기록할 수 없어요.');
  }
  return period;
}

DateTime _strictDay(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null || _day(parsed) != value) {
    throw const FormatException('올바른 날짜를 선택해 주세요.');
  }
  return parsed;
}

DateTime _strictMonth(String value) {
  final parsed = DateTime.tryParse('$value-01');
  if (parsed == null || value.length != 7) {
    throw const FormatException('올바른 연월을 선택해 주세요.');
  }
  return parsed;
}

String _day(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

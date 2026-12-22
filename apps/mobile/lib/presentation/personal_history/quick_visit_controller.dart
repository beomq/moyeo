import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/country_name.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:moyeo/presentation/personal_history/quick_visit_state.dart';
import 'package:uuid/uuid.dart';

final quickVisitControllerProvider =
    AutoDisposeNotifierProvider<QuickVisitController, QuickVisitState>(
      QuickVisitController.new,
    );

class QuickVisitController extends AutoDisposeNotifier<QuickVisitState> {
  static const maxCities = 100;
  static const _uuid = Uuid();
  String _idempotencyKey = _uuid.v4();
  var _active = true;

  @override
  QuickVisitState build() {
    ref.watch(personalHistoryAccountKeyProvider);
    ref.onDispose(() => _active = false);
    return const QuickVisitState();
  }

  void initialize(PersonalQuickCityVisit? visit) {
    if (visit == null || state.editing?.cityId == visit.cityId) return;
    state = QuickVisitState(
      editing: visit,
      rows: [
        QuickVisitDraftRow(
          destination: PersonalHistoryDestinationSelection(
            countryIso2: visit.countryIso2,
            countryName: koreanCountryName(visit.countryIso2),
            cityId: visit.cityId,
            cityName: visit.cityName,
            timezone: visit.timezone,
          ),
          visitCount: visit.undatedVisitCount,
        ),
      ],
    );
  }

  void setDestinations(List<PersonalHistoryDestinationSelection> selections) {
    if (state.isSubmitting || state.editing != null) return;
    final existing = {
      for (final row in state.rows) row.destination.cityId: row,
    };
    final canonical = selections.where(
      (item) => item.cityId?.trim().isNotEmpty == true,
    );
    final unique = <String>{};
    final rows = <QuickVisitDraftRow>[];
    for (final destination in canonical) {
      if (!unique.add(destination.cityId!)) continue;
      if (unique.length > maxCities) {
        state = state.copyWith(
          validationMessage: '최대 $maxCities곳까지 선택할 수 있어요.',
        );
        return;
      }
      rows.add(
        existing[destination.cityId] ??
            QuickVisitDraftRow(destination: destination),
      );
    }
    state = state.copyWith(rows: List.unmodifiable(rows), clearMessages: true);
  }

  void changeCount(String cityId, int delta) {
    if (state.isSubmitting) return;
    state = state.copyWith(
      rows: state.rows
          .map((row) {
            if (row.destination.cityId != cityId) return row;
            return row.copyWith(
              visitCount: (row.visitCount + delta).clamp(1, 10000),
            );
          })
          .toList(growable: false),
      clearMessages: true,
    );
  }

  Future<bool> save() async {
    if (!_active || state.isSubmitting) return false;
    if (state.rows.isEmpty) {
      state = state.copyWith(validationMessage: '도시를 하나 이상 선택해 주세요.');
      return false;
    }
    state = state.copyWith(
      status: QuickVisitSaveStatus.saving,
      clearMessages: true,
    );
    final gateway = ref.read(personalHistoryGatewayProvider);
    final editing = state.editing;
    final result =
        editing == null
            ? await gateway.createQuickVisitJourney(
              cityIds: state.rows
                  .map((row) => row.destination.cityId!)
                  .toList(growable: false),
              idempotencyKey: _idempotencyKey,
            )
            : await gateway.setQuickCityVisitCount(
              cityId: editing.cityId,
              count: state.rows.single.visitCount,
              idempotencyKey: _idempotencyKey,
            );
    if (!_active) return false;
    var saved = false;
    result.when(
      success: (_) {
        saved = true;
        _idempotencyKey = _uuid.v4();
        state = state.copyWith(
          status: QuickVisitSaveStatus.success,
          clearMessages: true,
        );
        ref.invalidate(personalHistoryControllerProvider);
      },
      failure:
          (error) =>
              state = state.copyWith(
                status: QuickVisitSaveStatus.error,
                errorMessage: error.toString().replaceFirst('Exception: ', ''),
              ),
    );
    return saved;
  }
}

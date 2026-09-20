import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:uuid/uuid.dart';

enum LegacyQuickVisitOrganizerStatus { loading, ready, saving, success, error }

@immutable
class LegacyQuickVisitOrganizerState {
  const LegacyQuickVisitOrganizerState({
    this.status = LegacyQuickVisitOrganizerStatus.loading,
    this.visits = const [],
    this.selectedCityIds = const {},
    this.message,
  });

  final LegacyQuickVisitOrganizerStatus status;
  final List<PersonalQuickCityVisit> visits;
  final Set<String> selectedCityIds;
  final String? message;

  bool get isSubmitting => status == LegacyQuickVisitOrganizerStatus.saving;

  LegacyQuickVisitOrganizerState copyWith({
    LegacyQuickVisitOrganizerStatus? status,
    List<PersonalQuickCityVisit>? visits,
    Set<String>? selectedCityIds,
    String? message,
    bool clearMessage = false,
  }) => LegacyQuickVisitOrganizerState(
    status: status ?? this.status,
    visits: visits ?? this.visits,
    selectedCityIds: selectedCityIds ?? this.selectedCityIds,
    message: clearMessage ? null : message ?? this.message,
  );
}

final legacyQuickVisitOrganizerControllerProvider = AutoDisposeNotifierProvider<
  LegacyQuickVisitOrganizerController,
  LegacyQuickVisitOrganizerState
>(LegacyQuickVisitOrganizerController.new);

class LegacyQuickVisitOrganizerController
    extends AutoDisposeNotifier<LegacyQuickVisitOrganizerState> {
  static const _uuid = Uuid();
  String _idempotencyKey = _uuid.v4();
  var _operation = 0;
  var _active = true;

  @override
  LegacyQuickVisitOrganizerState build() {
    ref.watch(personalHistoryAccountKeyProvider);
    ref.onDispose(() {
      _active = false;
      _operation++;
    });
    Future.microtask(load);
    return const LegacyQuickVisitOrganizerState();
  }

  Future<void> load() async {
    if (!_active) return;
    final operation = ++_operation;
    state = state.copyWith(
      status: LegacyQuickVisitOrganizerStatus.loading,
      clearMessage: true,
    );
    final result =
        await ref.read(personalHistoryGatewayProvider).listQuickCityVisits();
    if (!_active || operation != _operation) return;
    result.when(
      success:
          (visits) =>
              state = LegacyQuickVisitOrganizerState(
                status: LegacyQuickVisitOrganizerStatus.ready,
                visits: visits,
              ),
      failure:
          (error) =>
              state = LegacyQuickVisitOrganizerState(
                status: LegacyQuickVisitOrganizerStatus.error,
                message: _message(error),
              ),
    );
  }

  void toggle(String cityId) {
    if (state.isSubmitting) return;
    final selected = {...state.selectedCityIds};
    if (!selected.add(cityId)) selected.remove(cityId);
    state = state.copyWith(
      status: LegacyQuickVisitOrganizerStatus.ready,
      selectedCityIds: Set.unmodifiable(selected),
      clearMessage: true,
    );
  }

  Future<bool> save() async {
    if (!_active || state.isSubmitting) return false;
    if (state.selectedCityIds.isEmpty) {
      state = state.copyWith(
        status: LegacyQuickVisitOrganizerStatus.error,
        message: '같은 여행의 도시를 하나 이상 선택해 주세요.',
      );
      return false;
    }
    final operation = ++_operation;
    state = state.copyWith(
      status: LegacyQuickVisitOrganizerStatus.saving,
      clearMessage: true,
    );
    final cityIds = state.visits
        .where((visit) => state.selectedCityIds.contains(visit.cityId))
        .map((visit) => visit.cityId)
        .toList(growable: false);
    final result = await ref
        .read(personalHistoryGatewayProvider)
        .convertLegacyQuickVisitsToJourney(
          cityIds: cityIds,
          idempotencyKey: _idempotencyKey,
        );
    if (!_active || operation != _operation) return false;
    var saved = false;
    result.when(
      success: (_) {
        saved = true;
        _idempotencyKey = _uuid.v4();
        state = state.copyWith(
          status: LegacyQuickVisitOrganizerStatus.success,
          clearMessage: true,
        );
        ref.invalidate(personalHistoryControllerProvider);
      },
      failure:
          (error) =>
              state = state.copyWith(
                status: LegacyQuickVisitOrganizerStatus.error,
                message: _message(error),
              ),
    );
    return saved;
  }
}

String _message(Exception error) =>
    error.toString().replaceFirst('Exception: ', '');

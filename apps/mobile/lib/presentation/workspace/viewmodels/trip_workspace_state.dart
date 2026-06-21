import 'package:freezed_annotation/freezed_annotation.dart';
import '../../../../data/models/trip_models.dart';

part 'trip_workspace_state.freezed.dart';

@freezed
class TripWorkspaceState with _$TripWorkspaceState {
  const factory TripWorkspaceState.initial() = _Initial;
  const factory TripWorkspaceState.loading() = _Loading;
  const factory TripWorkspaceState.success(TripWorkspace workspace) = _Success;
  const factory TripWorkspaceState.error(String message) = _Error;
}

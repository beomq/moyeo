import 'package:freezed_annotation/freezed_annotation.dart';
import '../../../../data/models/trip_models.dart';

part 'profile_state.freezed.dart';

@freezed
sealed class ProfileState with _$ProfileState {
  const factory ProfileState.initial() = _Initial;
  const factory ProfileState.loading() = _Loading;
  const factory ProfileState.success(UserProfile profile) = _Success;
  const factory ProfileState.error(String message) = _Error;
}

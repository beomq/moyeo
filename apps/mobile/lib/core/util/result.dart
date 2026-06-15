import 'package:freezed_annotation/freezed_annotation.dart';

part 'result.freezed.dart';

@freezed
class Result<S, F extends Exception> with _$Result<S, F> {
  const factory Result.success(S value) = Success<S, F>;
  const factory Result.failure(F exception) = Failure<S, F>;
}

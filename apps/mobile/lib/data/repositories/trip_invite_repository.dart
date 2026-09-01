part of 'trip_repository.dart';

final _inviteTokenPattern = RegExp(r'^[A-Za-z0-9_-]{22}$');

extension TripInviteRepository on TripRepository {
  Future<Result<String, Exception>> createTripInvite({
    required String tripId,
    required String role,
  }) async {
    if (_currentUserIdReader() == null) {
      return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
    }

    try {
      final response = await _client.rpc(
        'create_trip_invite',
        params: {'p_trip_id': tripId, 'p_role': role},
      );
      if (response is! String || !_inviteTokenPattern.hasMatch(response)) {
        return Result.failure(Exception('유효한 초대 링크를 받지 못했습니다.'));
      }
      return Result.success(response);
    } on PostgrestException catch (error) {
      return Result.failure(Exception('초대 링크 생성 실패: ${error.message}'));
    } catch (_) {
      return Result.failure(Exception('초대 링크 생성 중 오류가 발생했습니다.'));
    }
  }
}

part of 'trip_repository.dart';

final _inviteTokenPattern = RegExp(r'^[A-Za-z0-9_-]{22}$');

final class InvitePreview {
  const InvitePreview._(this.title, this.period, this.memberTripId);

  final String title;
  final TripPeriod period;
  final String? memberTripId;

  InvitePreview asMember(String tripId) =>
      InvitePreview._(title, period, tripId);

  factory InvitePreview.parse(Object? value) {
    if (value is! Map<String, dynamic>) throw const FormatException();
    if (value case {
      'title': final String title,
      'start_date': final String from,
      'end_date': final String to,
      'is_member': final bool member,
    } when title.trim().isNotEmpty) {
      final period = TripPeriod(from, to);
      final id = value['trip_id'];
      if (!member && !value.containsKey('trip_id')) {
        return InvitePreview._(title, period, null);
      }
      if (member && id is String && _tripId.hasMatch(id)) {
        return InvitePreview._(title, period, id);
      }
    }
    throw const FormatException('Invalid invitation preview');
  }

  static final _tripId = RegExp(
    r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
  );
}

Exception _inviteError(PostgrestException error) {
  for (final refusal in InviteRefusal.values) {
    if (error.message == refusal.serverMessage) return refusal;
  }
  return error;
}

extension TripInviteRepository on TripRepository {
  Future<Result<InvitePreview, Exception>> previewTripInvite(
    String token,
  ) async {
    try {
      final data = await _client
          .rpc('preview_trip_invite', params: {'p_token': token})
          .timeout(const Duration(seconds: 15));
      return Result.success(InvitePreview.parse(data));
    } on PostgrestException catch (error) {
      return Result.failure(_inviteError(error));
    } on Exception catch (error) {
      return Result.failure(error);
    }
  }

  Future<Result<String, Exception>> _acceptTripInvite(
    String token, {
    Session? session,
  }) async {
    try {
      final request = _client.rpc(
        'accept_trip_invite',
        params: {'p_token': token},
      );
      // Bind this press to its account even if the SDK refreshes a session
      // asynchronously before sending. The manual code dialog uses SDK auth.
      final response =
          session == null
              ? await request
              : await request
                  .setHeader('Authorization', 'Bearer ${session.accessToken}')
                  .timeout(const Duration(seconds: 20));
      if (response is! String || response.isEmpty) {
        return Result.failure(Exception('초대 수락 후 여행 정보를 받지 못했어요.'));
      }
      sendTripPushes(_client, response);
      return Result.success(response);
    } on PostgrestException catch (e) {
      final error = _inviteError(e);
      if (session != null || error is InviteRefusal) {
        return Result.failure(error);
      }
      return Result.failure(Exception('초대 수락 실패: ${e.message}'));
    } on Exception catch (e) {
      if (session != null) return Result.failure(e);
      return Result.failure(Exception('초대 수락 중 오류 발생: $e'));
    }
  }

  Future<Result<String, Exception>> createTripInvite({
    required String tripId,
    required String role,
  }) async {
    if (_currentUserIdReader() == null) {
      return Result.failure(Exception('로그인 세션이 만료됐어요.'));
    }

    try {
      final response = await _client.rpc(
        'create_trip_invite',
        params: {'p_trip_id': tripId, 'p_role': role},
      );
      if (response is! String || !_inviteTokenPattern.hasMatch(response)) {
        return Result.failure(Exception('유효한 초대 링크를 받지 못했어요.'));
      }
      return Result.success(response);
    } on PostgrestException catch (error) {
      return Result.failure(Exception('초대 링크 생성 실패: ${error.message}'));
    } catch (_) {
      return Result.failure(Exception('초대 링크 생성 중 오류가 발생했어요.'));
    }
  }
}

import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef VisitCountryPage = ({
  Map<String, List<PersonalVisitDestination>> journeys,
  String? next,
});

final class PersonalVisitRepository {
  PersonalVisitRepository({required SupabaseClient client}) : _client = client;

  static const _journeySelect =
      'id,source_trip_id,title,date_precision,start_date,end_date,'
      'created_at,updated_at,'
      'personal_visit_destinations(source_stop_id)';
  final SupabaseClient _client;

  Future<Result<List<PersonalQuickCityVisit>, Exception>>
  listQuickCityVisits() async {
    try {
      final response = await _client.rpc(
        'list_my_quick_city_visits',
        params: const {},
      );
      return Result.success(
        _responseRows(
          response,
        ).map(PersonalQuickCityVisit.fromJson).toList(growable: false),
      );
    } on PostgrestException catch (error) {
      return _postgrestFailure('빠른 방문 목록 조회 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('빠른 방문 목록 응답 오류: $error'));
    }
  }

  Future<Result<List<PersonalVisitJourney>, Exception>> listJourneys() async {
    const pageSize = 1000;
    final journeys = <PersonalVisitJourney>[];
    try {
      while (true) {
        var query = _client.from('personal_visit_journeys').select(_journeySelect);
        if (journeys.isNotEmpty) {
          final cursor = journeys.last;
          final time = cursor.createdAt.toUtc().toIso8601String();
          query = query.or(
            'created_at.lt.$time,and(created_at.eq.$time,id.gt.${cursor.id})',
          );
        }
        final rows = await query
            .order('created_at', ascending: false)
            .order('id', ascending: true)
            .limit(pageSize);
        for (final row in rows) {
          final journey = PersonalVisitJourney.fromJson(row);
          if (journeys.isNotEmpty) {
            final last = journeys.last;
            final order = journey.createdAt.compareTo(last.createdAt);
            if (order > 0 || (order == 0 && journey.id.compareTo(last.id) <= 0)) {
              throw const FormatException('Invalid journey order');
            }
          }
          journeys.add(journey);
        }
        if (rows.length < pageSize) break;
      }
      return Result.success(List.unmodifiable(journeys));
    } on PostgrestException catch (error) {
      return _postgrestFailure('개인 방문 목록 조회 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('개인 방문 목록 응답 오류: $error'));
    }
  }

  /// RLS makes another account's ID indistinguishable from a deleted journey.
  Future<Result<PersonalVisitJourney?, Exception>> getJourney(String journeyId) async {
    try {
      final row = await _client.from('personal_visit_journeys')
          .select(_journeySelect).eq('id', journeyId).maybeSingle();
      if (row == null) return const Result.success(null);
      final journey = PersonalVisitJourney.fromJson(row);
      if (journey.id != journeyId) throw const FormatException('Unexpected journey');
      return Result.success(journey);
    } on PostgrestException catch (error) {
      return _postgrestFailure('개인 방문 조회 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('개인 방문 응답 오류: $error'));
    }
  }

  Future<Result<VisitCountryPage, Exception>> getCountryPage(
    String iso2, {String? afterJourneyId}
  ) async {
    const limit = 30;
    try {
      final page = _responseMap(await _client.rpc('my_visit_country_page', params: {
        'p_iso2': iso2,
        'p_after_journey_id': afterJourneyId,
        'p_limit': limit,
      }));
      final rows = _responseRows(page['rows']);
      final journeys = <String, List<PersonalVisitDestination>>{};
      String? previous = afterJourneyId;
      for (final row in rows) {
        final Object? id = row['journey_id'];
        if (id is! String || id.isEmpty ||
            (previous != null && id.compareTo(previous) <= 0)) {
          throw const FormatException('Invalid country journey order');
        }
        final stops = _responseRows(row['destinations'])
            .map(PersonalVisitDestination.fromJson).toList(growable: false);
        if (stops.isEmpty || stops.any((stop) =>
            stop.journeyId != id || stop.countryIso2 != iso2 ||
            stop.visitKind != PersonalVisitKind.visited)) {
          throw const FormatException('Invalid country journey group');
        }
        journeys[id] = List.unmodifiable(stops);
        previous = id;
      }
      final Object? next = page['next'];
      if (!page.containsKey('next') || rows.length > limit ||
          (next != null && (rows.length != limit || next != previous))) {
        throw const FormatException('Invalid country cursor');
      }
      return Result.success((
        journeys: Map.unmodifiable(journeys),
        next: next == null ? null : previous,
      ));
    } on PostgrestException catch (error) {
      return _postgrestFailure('국가 방문 조회 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('국가 방문 응답 오류: $error'));
    }
  }

  Future<Result<List<PersonalVisitDestination>, Exception>> listDestinations(
    String journeyId,
  ) => _listDestinationPages(journeyId: journeyId, operation: '개인 방문 목적지 조회');

  Future<Result<List<PersonalVisitDestination>, Exception>>
  listAllDestinations() => _listDestinationPages(operation: '전체 개인 방문 목적지 조회');

  Future<Result<List<PersonalVisitDestination>, Exception>>
  listShareDestinations() =>
      _listDestinationPages(shareOnly: true, operation: '공유 가능 방문 목적지 조회');

  static final _destinationUuid = RegExp(
    r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  );

  Future<Result<List<PersonalVisitDestination>, Exception>>
  _listDestinationPages({
    String? journeyId,
    bool shareOnly = false,
    required String operation,
  }) async {
    const pageSize = 1000;
    final destinations = <PersonalVisitDestination>[];
    // Within a journey the server resolves the UUID to a selection ordinal.
    // Only global and share reads use the UUID itself as the sort key.
    final seen = journeyId == null ? null : <String>{};
    String? afterId;

    try {
      while (true) {
        final response = await _client.rpc(
          shareOnly ? 'list_my_visit_share_destinations' : 'list_my_visit_destinations',
          params: {
            if (!shareOnly) 'p_journey_id': journeyId,
            'p_after_id': afterId,
            'p_limit': pageSize,
          },
        );
        final page = _responseRows(
          response,
        ).map(PersonalVisitDestination.fromJson).toList(growable: false);
        if (page.length > pageSize) {
          throw const FormatException('Oversized destination page');
        }
        for (final item in page) {
          if (!_destinationUuid.hasMatch(item.id)) {
            throw const FormatException('Invalid destination UUID');
          }
          if (seen != null) {
            if (item.journeyId != journeyId || !seen.add(item.id)) {
              throw const FormatException('Unexpected or repeated destination');
            }
          } else if (afterId != null && item.id.compareTo(afterId) <= 0) {
            throw const FormatException('Invalid destination cursor order');
          }
          destinations.add(item);
          afterId = item.id;
        }
        if (page.length < pageSize) break;
      }
      return Result.success(List.unmodifiable(destinations));
    } on PostgrestException catch (error) {
      return _postgrestFailure('$operation 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('$operation 응답 오류: $error'));
    }
  }

  Future<Result<PersonalVisitSummary, Exception>> getSummary() async {
    try {
      final response = await _client.rpc(
        'get_my_visit_summary',
        params: const {},
      );
      return Result.success(
        PersonalVisitSummary.fromJson(_responseMap(response)),
      );
    } on PostgrestException catch (error) {
      return _postgrestFailure('개인 방문 요약 조회 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('개인 방문 요약 응답 오류: $error'));
    }
  }

  Future<Result<String, Exception>> createQuickVisitJourney({
    required List<String> cityIds,
    required String idempotencyKey,
  }) => _journeyMutation('create_my_quick_visit_journey', {
    'p_city_ids': cityIds,
    'p_idempotency_key': idempotencyKey,
  }, '빠른 여행 저장 실패');

  Future<Result<String, Exception>> convertLegacyQuickVisitsToJourney({
    required List<String> cityIds,
    required String idempotencyKey,
  }) => _journeyMutation('convert_my_legacy_quick_visits_to_journey', {
    'p_city_ids': cityIds,
    'p_idempotency_key': idempotencyKey,
  }, '이전 빠른 기록 정리 실패');

  Future<Result<List<PersonalQuickCityVisit>, Exception>> addQuickCityVisits({
    required List<PersonalQuickCityVisitInput> rows,
    required String idempotencyKey,
  }) async {
    try {
      await _client.rpc(
        'add_my_quick_city_visits',
        params: {
          'p_rows': rows.map((row) => row.toRpcJson()).toList(growable: false),
          'p_idempotency_key': idempotencyKey,
        },
      );
      return listQuickCityVisits();
    } on PostgrestException catch (error) {
      return _postgrestFailure('빠른 방문 저장 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('빠른 방문 저장 응답 오류: $error'));
    }
  }

  Future<Result<bool, Exception>> setQuickCityVisitCount({
    required String cityId,
    required int count,
    required String idempotencyKey,
  }) async {
    try {
      await _client.rpc(
        'set_my_quick_city_visit_count',
        params: {
          'p_city_id': cityId,
          'p_undated_visit_count': count,
          'p_idempotency_key': idempotencyKey,
        },
      );
      return const Result.success(true);
    } on PostgrestException catch (error) {
      return _postgrestFailure('빠른 방문 수정 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('빠른 방문 수정 응답 오류: $error'));
    }
  }

  Future<Result<String, Exception>> convertQuickCityVisit({
    required String cityId,
    required String? title,
    required PersonalVisitPeriod period,
    required String idempotencyKey,
  }) => _journeyMutation('convert_my_quick_city_visit', {
    'p_city_id': cityId,
    'p_title': title,
    'p_date_precision': period.precision.name,
    'p_start_date': period.startDateParameter,
    'p_end_date': period.endDateParameter,
    'p_idempotency_key': idempotencyKey,
  }, '빠른 방문 날짜 추가 실패');

  Future<Result<List<String>, Exception>> createDetailedVisitsBulk({
    required List<PersonalDetailedVisitInput> rows,
    required String idempotencyKey,
  }) async {
    try {
      final response = await _client.rpc(
        'create_my_detailed_visits_bulk',
        params: {
          'p_rows': rows.map((row) => row.toRpcJson()).toList(growable: false),
          'p_idempotency_key': idempotencyKey,
        },
      );
      if (response is! List) {
        throw const FormatException('Expected journey UUID list response');
      }
      return Result.success(
        response
            .map((id) {
              if (id is! String || id.isEmpty) {
                throw const FormatException('Expected journey UUID response');
              }
              return id;
            })
            .toList(growable: false),
      );
    } on PostgrestException catch (error) {
      return _postgrestFailure('상세 여행 일괄 저장 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('상세 여행 일괄 저장 응답 오류: $error'));
    }
  }

  Future<Result<String, Exception>> createManualVisit({
    required String? title,
    required PersonalVisitPeriod period,
    required List<PersonalVisitDestinationInput> destinations,
    required String idempotencyKey,
  }) => _journeyMutation('create_manual_visit', {
    'p_title': title,
    ..._manualVisitParameters(
      period: period,
      destinations: destinations,
      idempotencyKey: idempotencyKey,
    ),
  }, '수동 방문 생성 실패');

  Future<Result<String, Exception>> updateManualVisit({
    required String journeyId,
    required String? title,
    required PersonalVisitPeriod period,
    required List<PersonalVisitDestinationInput> destinations,
    required String idempotencyKey,
  }) => _journeyMutation('update_my_visit', {
    'p_journey_id': journeyId,
    'p_title': title,
    ..._manualVisitParameters(
      period: period,
      destinations: destinations,
      idempotencyKey: idempotencyKey,
    ),
  }, '수동 방문 수정 실패');

  Future<Result<String, Exception>> importConfirmedTripVisit({
    required String tripId,
    required List<String> stopIds,
    required String idempotencyKey,
  }) => _journeyMutation('import_confirmed_trip_visit', {
    'p_trip_id': tripId,
    'p_stop_ids': stopIds,
    'p_idempotency_key': idempotencyKey,
  }, '확정 여행 방문 가져오기 실패');

  Future<Result<bool, Exception>> deleteVisit(String journeyId) async {
    try {
      final response = await _client.rpc(
        'delete_my_visit',
        params: {'p_journey_id': journeyId},
      );
      if (response is! bool) {
        throw const FormatException('Expected boolean delete response');
      }
      return Result.success(response);
    } on PostgrestException catch (error) {
      return _postgrestFailure('개인 방문 삭제 실패', error);
    } on Exception catch (error) {
      return Result.failure(Exception('개인 방문 삭제 응답 오류: $error'));
    }
  }

  Future<Result<String, Exception>> _journeyMutation(
    String rpc,
    Map<String, Object?> params,
    String operation,
  ) async {
    try {
      final response = await _client.rpc(rpc, params: params);
      if (response is! String || response.isEmpty) {
        throw const FormatException('Expected journey UUID response');
      }
      return Result.success(response);
    } on PostgrestException catch (error) {
      return _postgrestFailure(operation, error);
    } on Exception catch (error) {
      return Result.failure(Exception('$operation 응답 오류: $error'));
    }
  }

  static Map<String, Object?> _manualVisitParameters({
    required PersonalVisitPeriod period,
    required List<PersonalVisitDestinationInput> destinations,
    required String idempotencyKey,
  }) => {
    'p_date_precision': period.precision.name,
    'p_start_date': period.startDateParameter,
    'p_end_date': period.endDateParameter,
    'p_destinations': destinations
        .map((destination) => destination.toRpcJson())
        .toList(growable: false),
    'p_idempotency_key': idempotencyKey,
  };

  static Map<String, dynamic> _responseMap(Object? response) {
    if (response is Map<String, dynamic>) return response;
    if (response is Map) return Map<String, dynamic>.from(response);
    throw const FormatException('Expected object response');
  }

  static List<Map<String, dynamic>> _responseRows(Object? response) {
    if (response is! List) {
      throw const FormatException('Expected list response');
    }
    return response.map(_responseMap).toList(growable: false);
  }

  static Result<T, Exception> _postgrestFailure<T>(
    String operation,
    PostgrestException error,
  ) => Result.failure(Exception('$operation: ${error.message}'));
}

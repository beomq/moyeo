import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:moyeo/core/util/trip_period.dart';
import 'package:moyeo/core/util/trip_pictures.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/util/lifecycle_response.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/core/util/photo_pipeline.dart';
import 'package:moyeo/data/mappers/expense_mapper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/ordered_pages.dart';
import 'package:moyeo/data/repositories/trip_push_sender.dart';

part 'trip_invite_repository.dart';

typedef CurrentUserIdReader = String? Function();

enum WorkspaceSection {
  metadata,
  members,
  places,
  schedules,
  expenses,
  votes,
  photos,
  shopping,
}

/// 여행이 지워졌거나 더는 참여하지 않아 서버가 돌려주지 않는다. 연결 실패와 달리
/// 기기에 저장한 내용도 보여 주면 안 된다.
class TripUnavailable implements Exception {
  const TripUnavailable();

  @override
  String toString() => '존재하지 않는 여행이거나 접근 권한이 없어요.';
}

enum TripRemovalFailure implements Exception {
  owner('다른 멤버에게 여행장을 넘긴 뒤 나가 주세요.'),
  permission('여행을 변경할 권한이 없어요. 멤버 권한을 확인해 주세요.'),
  login('다시 로그인한 뒤 시도해 주세요.'),
  unavailable('여행을 찾을 수 없거나 삭제 권한이 없어요. 로그인한 계정과 여행장 권한을 확인해 주세요.'),
  unknown('결과를 확인하지 못했어요. 잠시 후 다시 시도해 주세요.');

  const TripRemovalFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Capture interested readers *before* a legacy mutation. A later subscriber
/// (including a new session of the same account) must not inherit its commit.
typedef WorkspaceCommit =
    void Function(WorkspaceSection section, String? tripId, String? expenseId);

extension WorkspaceCommits on TripRepository {
  static final _listeners = Expando<Set<WorkspaceCommit>>();

  VoidCallback observeCommits(WorkspaceCommit listener) {
    final listeners = _listeners[this] ??= {};
    listeners.add(listener);
    return () => listeners.remove(listener);
  }

  VoidCallback _commit(
    WorkspaceSection section, {
    String? tripId,
    String? expenseId,
  }) {
    final listeners = _listeners[this];
    final recipients = listeners?.toList() ?? const <WorkspaceCommit>[];
    return () {
      for (final recipient in recipients) {
        if (listeners!.contains(recipient)) {
          recipient(section, tripId, expenseId);
        }
      }
    };
  }
}

/// Short-lived signed Google Places photo URLs plus the headers required to
/// fetch them. Signed URLs expire quickly, so callers must not persist them.
class GooglePlacesPhotoUrls {
  const GooglePlacesPhotoUrls({required this.urls, required this.headers});

  static const empty = GooglePlacesPhotoUrls(
    urls: <String, String>{},
    headers: <String, String>{},
  );

  final Map<String, String> urls;
  final Map<String, String> headers;

  String? urlFor(String photoName) => urls[photoName];
}

/// An answer of accept_trip_invite that asking again cannot change.
enum InviteRefusal implements Exception {
  unavailable('invite_unavailable'),
  emailMismatch('invite_email_mismatch');

  const InviteRefusal(this.serverMessage);
  final String serverMessage;
}

class TripRepository {
  TripRepository({
    SupabaseClient? client,
    CurrentUserIdReader? currentUserIdReader,
    WebpEncoder encodeWebp = PhotoPipeline.encodeWebp,
  }) : _encodeWebp = encodeWebp,
       _client = client ?? Supabase.instance.client,
       _currentUserIdReader =
           currentUserIdReader ??
           (() => (client ?? Supabase.instance.client).auth.currentUser?.id);

  final SupabaseClient _client;
  final CurrentUserIdReader _currentUserIdReader;
  final WebpEncoder _encodeWebp;

  /// 저장됐는지 모르는 사진의 번호. 같은 사진을 다시 올리면 같은 번호를 쓴다.
  final _unansweredPhotos = <String, String>{};

  bool _isCurrentUser(String userId) => _currentUserIdReader() == userId;

  // 1. 여행 목록 가져오기 (listTrips)
  Future<Result<List<Trip>, Exception>> listTrips() async {
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      // 현재 사용자가 accepted 상태인 멤버십 리스트 조회
      final memberships = await orderedPages(
        () => _client
            .from('trip_members')
            .select('trip_id')
            .eq('user_id', userId)
            .eq('status', 'accepted')
            .order('trip_id'),
        key: 'trip_id',
        current: () => _isCurrentUser(userId),
      );

      final List<String> tripIds =
          memberships.map((m) => m['trip_id'] as String).toList();

      if (tripIds.isEmpty) {
        return const Result.success([]);
      }

      // Bound the IN filter as well as each response (UUIDs in a GET URL).
      final trips = <Trip>[];
      for (var i = 0; i < tripIds.length; i += 100) {
        final batch = tripIds.skip(i).take(100).toSet();
        final rows = await _client
            .from('trips')
            .select()
            .inFilter('id', batch.toList())
            .order('start_date')
            .order('id');
        if (!_isCurrentUser(userId)) throw Exception('로그인 사용자가 변경됐어요.');
        for (final row in rows) {
          if (!batch.remove(row['id'])) {
            throw const FormatException('Invalid trip');
          }
          trips.add(_mapTrip(row));
        }
        if (batch.isNotEmpty) throw Exception('여행 목록이 변경됐어요. 다시 시도해 주세요.');
      }
      trips.sort((a, b) {
        final order = b.startDate.compareTo(a.startDate);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
      return Result.success(trips);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('데이터베이스 조회 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('여행 목록 로드 중 알 수 없는 오류 발생: $e'));
    }
  }

  Future<Result<List<TripMember>, Exception>> listAcceptedTripMembers(
    String tripId,
  ) async {
    try {
      final memberRows = await _loadAcceptedTripMemberRows(tripId);

      final members = memberRows.map(_mapMember).toList();
      return Result.success(members);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('여행 멤버 조회 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('여행 멤버 조회 중 오류 발생: $e'));
    }
  }

  Future<Result<String, Exception>> acceptTripInvite(String token) =>
      _acceptTripInvite(token);

  Future<Result<String, Exception>> acceptInviteLink(
    String token,
    Session session,
  ) => _acceptTripInvite(token, session: session);

  Future<Result<String, Exception>> createTripWithOwner({
    required String title,
    required String startDate,
    required String endDate,
    required String country,
    required String city,
    required String currency,
  }) async {
    try {
      final currentUserId = _client.auth.currentUser?.id;
      if (currentUserId == null) {
        return Result.failure(AuthSessionMissingException());
      }

      final description = jsonEncode({
        'country': country,
        'city': city,
        'coverImageUrl': '',
        'treasurerId': currentUserId,
      });

      final response = await _client.rpc(
        'create_trip_with_owner',
        params: {
          'p_title': title,
          'p_start_date': startDate,
          'p_end_date': endDate,
          'p_description': description,
          'p_base_currency': currency,
          'p_gphotos_album_url': '',
        },
      );

      final tripId = response as String?;
      if (tripId == null || tripId.isEmpty) {
        return Result.failure(Exception('여행 생성 후 여행 정보를 받지 못했어요.'));
      }

      return Result.success(tripId);
    } on AuthException catch (e) {
      return Result.failure(e);
    } on PostgrestException catch (e) {
      return Result.failure(e);
    } catch (e) {
      return Result.failure(Exception('여행 생성 중 오류 발생: $e'));
    }
  }

  // 2. 개별 여행 워크스페이스 데이터 가져오기 (getTripWorkspace)
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) => getWorkspaceSections(
    tripId,
    {...WorkspaceSection.values}
      ..removeWhere((s) => !includePhotos && s == WorkspaceSection.photos),
  );

  Future<Result<TripWorkspace, Exception>> getWorkspaceSections(
    String tripId,
    Set<WorkspaceSection> sections, {
    TripWorkspace? base,
    Future<List<Expense>> Function()? completeExpenses,
    bool Function()? current,
  }) async {
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      if (base != null && base.trip.id != tripId) {
        throw const FormatException('Invalid workspace trip');
      }
      bool valid() => _isCurrentUser(userId) && (current?.call() ?? true);
      if (!valid()) throw Exception('로그인 사용자가 변경됐어요.');
      final has = sections.contains;
      Future<List<Map<String, dynamic>>> load(
        WorkspaceSection section,
        String table,
        String order, {
        String select = '*',
        String? versionKey,
      }) {
        if (!has(section)) return Future.value([]);
        return orderedPages(
          () {
            final rows = _client
                .from(table)
                .select(select)
                .eq('trip_id', tripId);
            return (order == 'id' ? rows : rows.order(order)).order(
              'id',
              ascending: true,
            );
          },
          tripId: tripId,
          current: valid,
          versionKey: versionKey,
        );
      }

      // 다른 조회가 실패해도 여행 조회가 정상적으로 빈 답을 줬는지 구별한다.
      var tripMissing = false;
      Future<Map<String, dynamic>?> readTrip() async {
        if (!has(WorkspaceSection.metadata)) return null;
        final row =
            await _client.from('trips').select('*').eq('id', tripId).maybeSingle();
        tripMissing = row == null;
        return row;
      }

      final reads = <Future<dynamic>>[
        readTrip(),
        has(WorkspaceSection.members)
            ? _loadAcceptedTripMemberRows(tripId)
            : Future.value([]),
        load(WorkspaceSection.places, 'places', 'created_at'),
        load(WorkspaceSection.schedules, 'schedules', 'sort_order'),
        completeExpenses != null && has(WorkspaceSection.expenses)
            ? completeExpenses()
            : load(
              WorkspaceSection.expenses,
              'expenses',
              'expense_date',
              select: '*, expense_participants(*)',
            ),
        load(WorkspaceSection.votes, 'schedule_votes', 'id'),
        load(WorkspaceSection.photos, 'photos', 'taken_at'),
        load(
          WorkspaceSection.shopping,
          'shopping_items',
          'created_at',
          versionKey: 'updated_at',
          select:
              'id,trip_id,name,category,target_price::text,actual_price::text,'
              'currency,memo,image_url,is_purchased,created_by,created_at,updated_at',
        ),
      ];

      final List<dynamic> results;
      try {
        results = await Future.wait(reads);
      } on Exception {
        if (tripMissing && valid()) {
          return Result.failure(const TripUnavailable());
        }
        rethrow;
      }

      if (!valid()) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      final Map<String, dynamic>? tripRow = results[0] as Map<String, dynamic>?;
      if ((has(WorkspaceSection.metadata) && tripRow?['id'] != tripId) ||
          (tripRow == null && base == null)) {
        return Result.failure(const TripUnavailable());
      }

      final List<dynamic> memberRows = results[1] as List<dynamic>;
      final List<dynamic> placeRows = results[2] as List<dynamic>;
      final List<dynamic> scheduleRows = results[3] as List<dynamic>;
      final List<dynamic> expenseRows = results[4] as List<dynamic>;
      final List<dynamic> voteRows = results[5] as List<dynamic>;
      final List<dynamic> photoRows = results[6] as List<dynamic>;
      final List<dynamic> shoppingRows = results[7] as List<dynamic>;

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      // 3) Dart 모델 맵핑
      final trip = tripRow == null ? base!.trip : _mapTrip(tripRow);
      final List<TripMember> members =
          memberRows.map((m) => _mapMember(m)).toList();
      final List<Place> places = placeRows.map((p) => _mapPlace(p)).toList();
      final List<ScheduleItem> schedules =
          scheduleRows.map((s) => _mapSchedule(s)).toList();
      final expenses =
          completeExpenses == null
              ? expenseRows.map((e) => mapExpenseRow(e)).toList()
              : expenseRows.cast<Expense>();
      final List<ScheduleVote> scheduleVotes =
          voteRows.map((v) => _mapScheduleVote(v)).toList();
      final List<Photo> photos =
          has(WorkspaceSection.photos)
              ? photoRows.map((p) => _mapPhoto(p)).toList()
              : base?.photos ?? [];
      final List<ShoppingItem> shoppingItems =
          shoppingRows.map((s) => _mapShoppingItem(s)).toList();

      final workspace = TripWorkspace(
        trip: trip,
        members: has(WorkspaceSection.members) ? members : base?.members ?? [],
        places: has(WorkspaceSection.places) ? places : base?.places ?? [],
        schedules:
            has(WorkspaceSection.schedules) ? schedules : base?.schedules ?? [],
        expenses:
            has(WorkspaceSection.expenses) ? expenses : base?.expenses ?? [],
        photos: photos,
        scheduleVotes:
            has(WorkspaceSection.votes)
                ? scheduleVotes
                : base?.scheduleVotes ?? [],
        shoppingItems:
            has(WorkspaceSection.shopping)
                ? shoppingItems
                : base?.shoppingItems ?? [],
      );

      if (!valid()) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      return Result.success(
        sanitizeTripWorkspaceForViewer(workspace: workspace, viewerId: userId),
      );
    } on PostgrestException catch (e) {
      return Result.failure(Exception('데이터베이스 쿼리 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('워크스페이스 로드 중 알 수 없는 오류 발생: $e'));
    }
  }

  // 3. 일정 순서 업데이트 (updateScheduleOrder)
  Future<Result<void, Exception>> updateScheduleOrder(
    String scheduleId,
    int newOrder,
  ) async {
    try {
      await _client
          .from('schedules')
          .update({'sort_order': newOrder})
          .eq('id', scheduleId);
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('일정 순서 업데이트 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('일정 순서 업데이트 중 오류 발생: $e'));
    }
  }

  // 4. 여러 일정 순서 일괄 업데이트 (updateSchedulesOrder)
  Future<Result<void, Exception>> updateSchedulesOrder(
    List<Map<String, dynamic>> updates,
  ) async {
    try {
      for (final update in updates) {
        await _client
            .from('schedules')
            .update({'sort_order': update['sort_order']})
            .eq('id', update['id']);
      }
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('일정 순서 일괄 업데이트 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('일정 순서 일괄 업데이트 중 오류 발생: $e'));
    }
  }

  // 4-1. 단일 일정의 start_at 갱신 (날짜 간 이동 시 사용)
  Future<Result<void, Exception>> updateScheduleStartAt(
    String scheduleId,
    String startAt,
  ) async {
    try {
      await _client
          .from('schedules')
          .update({'start_at': startAt})
          .eq('id', scheduleId);
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('일정 날짜 업데이트 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('일정 날짜 업데이트 중 오류 발생: $e'));
    }
  }

  Future<Result<void, Exception>> setScheduleVote({
    required String tripId,
    required String scheduleId,
    required String userId,
    required bool vote,
  }) async {
    try {
      final existing =
          await _client
              .from('schedule_votes')
              .select('id')
              .eq('schedule_id', scheduleId)
              .eq('user_id', userId)
              .maybeSingle();

      if (existing != null) {
        await _client
            .from('schedule_votes')
            .update({'vote': vote})
            .eq('id', existing['id']);
      } else {
        await _client.from('schedule_votes').insert({
          'trip_id': tripId,
          'schedule_id': scheduleId,
          'user_id': userId,
          'vote': vote,
        });
      }

      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('투표 업데이트 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('투표 업데이트 중 오류 발생: $e'));
    }
  }

  Future<Result<void, Exception>> toggleScheduleVote({
    required String tripId,
    required String scheduleId,
    required String userId,
    required bool vote,
  }) async {
    try {
      final existing =
          await _client
              .from('schedule_votes')
              .select('id, vote')
              .eq('schedule_id', scheduleId)
              .eq('user_id', userId)
              .maybeSingle();

      if (existing != null) {
        if (existing['vote'] == vote) {
          await _client
              .from('schedule_votes')
              .delete()
              .eq('id', existing['id']);
        } else {
          await _client
              .from('schedule_votes')
              .update({'vote': vote})
              .eq('id', existing['id']);
        }
      } else {
        await _client.from('schedule_votes').insert({
          'trip_id': tripId,
          'schedule_id': scheduleId,
          'user_id': userId,
          'vote': vote,
        });
      }

      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('투표 처리 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('투표 처리 중 오류 발생: $e'));
    }
  }

  Future<Result<void, Exception>> deleteSchedule(String scheduleId) async {
    try {
      await _client.from('schedules').delete().eq('id', scheduleId);
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('일정 삭제 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('일정 삭제 중 오류 발생: $e'));
    }
  }

  // ==================== [DB Row to Dart Model Mapping Helper] ====================

  Future<Uint8List> downloadTripCover(
    String tripId,
    String path,
    String viewerId,
  ) async {
    if (!validTripCover(tripId, path) || !_isCurrentUser(viewerId)) {
      throw const FormatException('잘못된 여행 커버 요청이에요.');
    }
    final bytes = await _client.storage.from('trip-assets').download(path);
    if (!_isCurrentUser(viewerId)) throw Exception('로그인 사용자가 변경됐어요.');
    return bytes;
  }

  Trip _mapTrip(Map<String, dynamic> row) {
    return Trip(
      id: row['id'] as String,
      title: row['title'] as String,
      startDate: row['start_date'] as String,
      endDate: row['end_date'] as String,
      description: cacheableTripDescription(row['description'] ?? ''),
      baseCurrency: row['base_currency'] as String,
      gphotosAlbumUrl: row['gphotos_album_url'] as String?,
    );
  }

  Future<List<Map<String, dynamic>>> _loadAcceptedTripMemberRows(
    String tripId,
  ) async {
    final responses = await Future.wait<dynamic>([
      orderedPages(
        () => _client
            .from('trip_members')
            .select('user_id,role,status')
            .eq('trip_id', tripId)
            .eq('status', 'accepted')
            .order('user_id', ascending: true),
        key: 'user_id',
      ),
      orderedPages(
        () => _client
            .rpc('list_trip_member_displays', params: {'p_trip_id': tripId})
            .order('id', ascending: true),
      ),
    ]);
    final memberRows = responses[0] as List<dynamic>;
    final displayRows = responses[1] as List<dynamic>;
    final displaysByUserId = <String, Map<String, dynamic>>{};
    for (final row in displayRows) {
      final display = row as Map<String, dynamic>;
      displaysByUserId[display['id'] as String] = display;
    }
    if (memberRows.length != displaysByUserId.length ||
        memberRows.any((m) => !displaysByUserId.containsKey(m['user_id']))) {
      throw const FormatException('멤버 목록이 변경됐어요. 다시 시도해 주세요.');
    }

    return memberRows.map((row) {
      final member = row as Map<String, dynamic>;
      return {
        ...member,
        'member_display': displaysByUserId[member['user_id'] as String],
      };
    }).toList();
  }

  TripMember _mapMember(Map<String, dynamic> row) {
    final display = row['member_display'] as Map<String, dynamic>?;
    final rawAvatar = display?['avatar_url'] as String?;
    final norm = normalizeAvatarPath(rawAvatar);
    final avatarUrl = norm ?? rawAvatar;

    return TripMember(
      id: row['user_id'] as String,
      name: display?['name'] as String? ?? '여행 멤버',
      avatarUrl: avatarUrl,
      role: row['role'] as String,
      status: row['status'] as String,
      uploadCount: 0,
    );
  }

  Place _mapPlace(Map<String, dynamic> row) {
    final String memo = row['memo'] ?? '';

    return Place(
      id: row['id'] as String,
      tripId: row['trip_id'] as String,
      name: row['name'] as String,
      address: row['address'] ?? '',
      lat: (row['lat'] as num).toDouble(),
      lng: (row['lng'] as num).toDouble(),
      category: row['category'] as String,
      memo: memo,
      review: row['review'] ?? '',
      isWishlist: row['is_wishlist'] as bool,
    );
  }

  ScheduleItem _mapSchedule(Map<String, dynamic> row) {
    return ScheduleItem(
      id: row['id'] as String,
      tripId: row['trip_id'] as String,
      placeId: row['place_id'] as String?,
      title: row['title'] as String,
      description: row['description'] ?? '',
      startAt: row['start_at'] as String?,
      endAt: row['end_at'] as String?,
      sortOrder: row['sort_order'] as num,
      createdBy: row['created_by'] as String,
      status: row['status'] as String? ?? 'confirmed',
      stopId: row['stop_id'] as String?,
      departureStopId: row['departure_stop_id'] as String?,
      arrivalStopId: row['arrival_stop_id'] as String?,
      localStartDate: row['local_start_date'] as String?,
      localStartTime: row['local_start_time'] as String?,
      timezone: row['timezone'] as String?,
      localEndDate: row['local_end_date'] as String?,
      localEndTime: row['local_end_time'] as String?,
      endTimezone: row['end_timezone'] as String?,
    );
  }

  ScheduleVote _mapScheduleVote(Map<String, dynamic> row) {
    return ScheduleVote(
      id: row['id'] as String,
      tripId: row['trip_id'] as String,
      scheduleId: row['schedule_id'] as String,
      userId: row['user_id'] as String,
      vote: row['vote'] as bool,
      createdAt: row['created_at'] as String,
    );
  }

  Photo _mapPhoto(Map<String, dynamic> row) {
    final thumb = row['thumbnail_url'] as String;
    final comp = row['compressed_url'] as String;
    final orig = row['original_url'] as String?;

    return Photo(
      id: row['id'] as String,
      tripId: row['trip_id'] as String,
      scheduleId: row['schedule_id'] as String?,
      storagePath: orig ?? comp,
      uploadedBy: row['uploaded_by'] as String,
      uploadedAt: row['created_at'] ?? '',
      lat: row['lat'] != null ? (row['lat'] as num).toDouble() : null,
      lng: row['lng'] != null ? (row['lng'] as num).toDouble() : null,
      takenAt: row['taken_at'] as String?,
      displayUrl: comp,
      thumbnailUrl: thumb,
    );
  }

  // 11. 쇼핑 아이템 추가 (createShoppingItem)
  Future<Result<ShoppingItem, Exception>> createShoppingItem(
    ShoppingItem item,
  ) async {
    try {
      final currentUserId = _client.auth.currentUser?.id;
      debugPrint(
        'createShoppingItem: tripId=${item.tripId}, userId=$currentUserId',
      );
      final response =
          await _client
              .from('shopping_items')
              .insert({
                'trip_id': item.tripId,
                'name': item.name,
                'category': item.category,
                'target_price': item.targetPrice,
                'actual_price': item.actualPrice,
                'currency': item.currency,
                'memo': item.memo,
                'image_url': storedPicture(item.imageUrl),
                'is_purchased': item.isPurchased,
                'created_by': currentUserId,
              })
              .select()
              .single();
      return Result.success(_mapShoppingItem(response));
    } on PostgrestException catch (e) {
      debugPrint(
        'createShoppingItem PostgrestException: message=${e.message}, code=${e.code}, details=${e.details}, hint=${e.hint}',
      );
      return Result.failure(
        Exception(
          '쇼핑 아이템 추가 실패: ${e.message} (code: ${e.code}, details: ${e.details})',
        ),
      );
    } catch (e) {
      debugPrint('createShoppingItem Generic Exception: $e');
      return Result.failure(Exception('쇼핑 아이템 추가 중 오류 발생: $e'));
    }
  }

  // 12. 쇼핑 아이템 수정 (updateShoppingItem)
  Future<Result<ShoppingItem, Exception>> updateShoppingItem(
    ShoppingItem item,
  ) async {
    try {
      final response =
          await _client
              .from('shopping_items')
              .update({
                'name': item.name,
                'category': item.category,
                'target_price': item.targetPrice,
                'actual_price': item.actualPrice,
                'currency': item.currency,
                'memo': item.memo,
                'image_url': storedPicture(item.imageUrl),
                'is_purchased': item.isPurchased,
                'updated_at': DateTime.now().toIso8601String(),
              })
              .eq('id', item.id)
              .select()
              .single();
      return Result.success(_mapShoppingItem(response));
    } on PostgrestException catch (e) {
      return Result.failure(Exception('쇼핑 아이템 수정 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('쇼핑 아이템 수정 중 오류 발생: $e'));
    }
  }

  // 13. 쇼핑 아이템 삭제 (deleteShoppingItem)
  Future<Result<void, Exception>> deleteShoppingItem(String id) async {
    try {
      await _client.from('shopping_items').delete().eq('id', id);
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('쇼핑 아이템 삭제 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('쇼핑 아이템 삭제 중 오류 발생: $e'));
    }
  }

  // 14. 쇼핑 아이템 이미지 업로드
  Future<Result<String, Exception>> uploadShoppingImage({
    required String tripId,
    required String itemId,
    required File file,
  }) async {
    try {
      final fileName =
          '${DateTime.now().millisecondsSinceEpoch}_${file.path.split('/').last}';
      final storagePath = 'shopping/$tripId/$itemId/$fileName';

      await PhotoPipeline.uploadWithoutPlace(
        file,
        (clean) =>
            _client.storage.from('trip-assets').upload(storagePath, clean),
      );
      return Result.success(storagePath);
    } on StorageException catch (e) {
      return Result.failure(Exception('이미지 업로드 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('이미지 업로드 중 오류 발생: $e'));
    }
  }

  // 15. 쇼핑 아이템을 개인 쇼핑 경비로 등록
  Future<Result<Expense, Exception>> convertShoppingItemToExpense({
    required ShoppingItem item,
  }) async {
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      final price = item.actualPrice ?? item.targetPrice ?? 0.0;
      if (price <= 0) {
        return Result.failure(Exception('금액이 0보다 커야 해요.'));
      }

      final memo = jsonEncode({
        'payerType': 'individual',
        'payMethod': 'cash',
        'isDeposit': false,
        'isRequest': false,
        'usageType': 'private',
        'paymentType': 'private',
        'splitType': 'unconfigured',
        'excludedMembers': <String>[],
        'splits': <String, double>{},
        'settledSplits': <String, bool>{},
      });

      if (!_isPrivateExpenseIntentValid(
        userId: userId,
        paidBy: userId,
        usageType: 'private',
        memo: memo,
        hasChildren: false,
      )) {
        return Result.failure(Exception('비공개 경비 조건이 올바르지 않아요.'));
      }

      final response =
          await _client
              .from('expenses')
              .insert({
                'trip_id': item.tripId,
                'title': item.name,
                'total_amount': price,
                'currency': item.currency,
                'fx_rate': 1.0,
                'paid_by': userId,
                'visibility': ExpenseVisibility.private.name,
                'split_type': 'equal',
                'expense_date': DateTime.now().toIso8601String().substring(
                  0,
                  10,
                ),
                'memo': memo,
                'usage_type': 'private',
                'settlement_status': 'settled',
              })
              .select()
              .single();

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      return Result.success(mapExpenseRow(response));
    } on PostgrestException catch (e) {
      return Result.failure(Exception('경비 등록 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('경비 등록 중 오류 발생: $e'));
    }
  }

  static final _decimalPrice = RegExp(r'^-?[0-9]+(?:\.[0-9]+)?$');

  // Legacy insert/update responses contain JSON numbers, not exact decimals.
  static ({String? text, double? legacy}) _shoppingPrice(Object? raw) {
    if (raw == null) return (text: null, legacy: null);
    if (raw is num && raw.isFinite) return (text: null, legacy: raw.toDouble());
    if (raw is! String || !_decimalPrice.hasMatch(raw)) {
      throw const FormatException('Invalid shopping price');
    }
    final legacy = double.parse(raw);
    return (text: raw, legacy: legacy.isFinite ? legacy : null);
  }

  ShoppingItem _mapShoppingItem(Map<String, dynamic> row) {
    final target = _shoppingPrice(row['target_price']);
    final actual = _shoppingPrice(row['actual_price']);
    return ShoppingItem(
      id: row['id'] as String,
      tripId: row['trip_id'] as String,
      name: row['name'] as String,
      category: row['category'] as String? ?? 'etc',
      targetPrice: target.legacy,
      actualPrice: actual.legacy,
      targetPriceText: target.text,
      actualPriceText: actual.text,
      currency: row['currency'] as String? ?? 'JPY',
      memo: row['memo'] as String?,
      imageUrl: row['image_url'] as String?,
      isPurchased: row['is_purchased'] as bool? ?? false,
      createdBy: row['created_by'] as String,
      createdAt: row['created_at'] as String,
      updatedAt: row['updated_at'] as String,
    );
  }

  // 19. 사진 업로드 및 데이터베이스 등록 (uploadPhoto)
  Future<Result<Photo, Exception>> uploadPhoto({
    required String tripId,
    required File file,
    String? scheduleId,
  }) async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      // 1) EXIF 추출
      final exif = await PhotoPipeline.readExif(file);

      // 2) 업로드 경로 생성. 다시 고른 사진은 파일 이름이 달라서 내용으로 알아본다
      final content = await sha256.bind(file.openRead()).first;
      final attempt = '$userId $tripId $scheduleId $content';
      final plan = PhotoPipeline.buildUploadPlan(
        tripId: tripId,
        photoId: _unansweredPhotos[attempt] ??= const Uuid().v4(),
        originalFileName: file.path.split('/').last,
      );

      // 3) WebP 로 바꿔 업로드 (trip-assets 버킷). 만든 파일은 끝나면 지운다
      await PhotoPipeline.withVariants(
        file,
        (variants) => Future.wait([
          PhotoPipeline.uploadWithoutPlace(
            variants.original,
            (clean) => _uploadOnce(plan.originalPath, clean),
          ),
          _uploadOnce(plan.compressedPath, variants.compressed),
          _uploadOnce(plan.thumbnailPath, variants.thumbnail),
        ]),
        encode: _encodeWebp,
      );

      // 5) 데이터베이스에 사진 정보 기록
      final response = await _insertOnce('photos', {
        'id': plan.photoId,
        'trip_id': tripId,
        if (scheduleId != null) 'schedule_id': scheduleId,
        'original_url': plan.originalPath,
        'compressed_url': plan.compressedPath,
        'thumbnail_url': plan.thumbnailPath,
        'uploaded_by': userId,
        // taken_at은 NOT NULL이므로 EXIF 없으면 현재 시간 사용
        'taken_at': (exif.takenAt ?? DateTime.now()).toIso8601String(),
      }, author: 'uploaded_by');
      _unansweredPhotos.remove(attempt);

      return Result.success(_mapPhoto(response));
    } on PostgrestException catch (e) {
      return Result.failure(Exception('사진 정보 DB 등록 실패: ${e.message}'));
    } on StorageException catch (e) {
      return Result.failure(Exception('스토리지 파일 업로드 실패: ${e.message}'));
    }
  }

  /// 경로에 사진 번호가 들어 있어, 이미 있는 파일은 앞서 올린 같은 파일이다.
  Future<void> _uploadOnce(String path, File file) async {
    try {
      await _client.storage.from('trip-assets').upload(path, file);
    } on StorageException catch (e) {
      if (e.statusCode != '409') rethrow;
    }
  }

  /// 앱이 정한 번호로 저장한다. 23505는 답을 잃은 앞 요청이 이미 저장됐다는
  /// 뜻이라, 그 번호로 [author]가 나인 줄을 읽는다.
  Future<Map<String, dynamic>> _insertOnce(
    String table,
    Map<String, Object?> row, {
    required String author,
    String columns = '*',
  }) async {
    try {
      return await _client.from(table).insert(row).select(columns).single();
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow;
      return await _ownRow(table, row, author: author, columns: columns);
    }
  }

  Future<Map<String, dynamic>> _ownRow(
    String table,
    Map<String, Object?> row, {
    required String author,
    required String columns,
  }) => _client
      .from(table)
      .select(columns)
      .eq('id', row['id']!)
      .eq('trip_id', row['trip_id']!)
      .eq(author, row[author]!)
      .single();

  // 20. 사용자 프로필 조회 (getProfile)
  Future<Result<UserProfile, Exception>> getProfile(String userId) async {
    try {
      final response =
          await _client.from('profiles').select('*').eq('id', userId).single();

      return Result.success(_mapUserProfile(response));
    } on PostgrestException catch (e) {
      return Result.failure(Exception('프로필 조회 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('프로필 조회 중 오류 발생: $e'));
    }
  }

  // 21. 사용자 프로필 수정 (updateProfile)
  Future<Result<UserProfile, Exception>> updateProfile({
    required String userId,
    String? name,
    String? avatarUrl,
    String? baseCurrency,
  }) async {
    try {
      final updates = <String, dynamic>{};
      if (name != null) updates['name'] = name;
      if (avatarUrl != null) updates['avatar_url'] = storedPicture(avatarUrl);
      if (baseCurrency != null) updates['base_currency'] = baseCurrency;

      if (updates.isEmpty) {
        return getProfile(userId);
      }

      final response =
          await _client
              .from('profiles')
              .update(updates)
              .eq('id', userId)
              .select()
              .single();

      return Result.success(_mapUserProfile(response));
    } on PostgrestException catch (e) {
      return Result.failure(Exception('프로필 수정 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('프로필 수정 중 오류 발생: $e'));
    }
  }

  // 22. 사용자 아바타 이미지 업로드 (uploadAvatar)
  Future<Result<String, Exception>> uploadAvatar({
    required String userId,
    required File file,
  }) async {
    try {
      final fileName =
          '${DateTime.now().millisecondsSinceEpoch}_${file.path.split('/').last}';
      final storagePath = 'avatars/$userId/$fileName';

      // Supabase Storage에 업로드 (trip-assets 버킷)
      await PhotoPipeline.uploadWithoutPlace(
        file,
        (clean) =>
            _client.storage.from('trip-assets').upload(storagePath, clean),
      );

      return Result.success(storagePath);
    } on StorageException catch (e) {
      return Result.failure(Exception('아바타 업로드 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('아바타 업로드 중 오류 발생: $e'));
    }
  }

  UserProfile _mapUserProfile(Map<String, dynamic> row) {
    final avatar = row['avatar_url'] as String?;
    return UserProfile(
      id: row['id'] as String,
      email: row['email'] as String,
      name: row['name'] as String?,
      avatarUrl: normalizeAvatarPath(avatar) ?? avatar,
      createdAt: row['created_at'] as String,
      baseCurrency: row['base_currency'] as String? ?? 'KRW',
    );
  }

  // 23. 정산 정보 등록 및 업데이트 (registerSettlement)
  Future<Result<bool, Exception>> registerSettlement({
    required String expenseId,
    required List<Map<String, dynamic>> participants,
  }) async {
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final security = await _loadEditableExpense(expenseId, userId);
      if (security == null ||
          security.visibility == ExpenseVisibility.private) {
        return Result.failure(Exception('비공개 경비에는 정산 참여자를 추가할 수 없어요.'));
      }
      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      await _client
          .from('expense_participants')
          .delete()
          .eq('expense_id', expenseId);

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      if (participants.isNotEmpty) {
        await _client
            .from('expense_participants')
            .insert(
              participants
                  .map(
                    (p) => {
                      'expense_id': expenseId,
                      'user_id': p['userId'],
                      'amount': p['amount'],
                      'is_settled': false,
                    },
                  )
                  .toList(),
            );
        if (!_isCurrentUser(userId)) {
          return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
        }
      }

      await _client
          .from('expenses')
          .update({'settlement_status': 'unsettled'})
          .eq('id', expenseId);

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      return const Result.success(true);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('정산 등록 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('정산 등록 중 오류 발생: $e'));
    }
  }

  // 평점 목록 조회
  Future<Result<List<PlaceRating>, Exception>> getPlaceRatings(
    String placeId,
  ) async {
    try {
      final Map<String, dynamic>? place =
          await _client
              .from('places')
              .select('trip_id')
              .eq('id', placeId)
              .maybeSingle();
      final tripId = place?['trip_id'] as String?;
      if (tripId == null || tripId.isEmpty) {
        return Result.failure(Exception('장소를 찾을 수 없거나 접근 권한이 없어요.'));
      }

      final responses = await Future.wait<dynamic>([
        _client
            .from('place_ratings')
            .select('user_id, rating')
            .eq('place_id', placeId),
        _client.rpc('list_trip_member_displays', params: {'p_trip_id': tripId}),
      ]);
      final data = responses[0] as List<dynamic>;
      final displayRows = responses[1] as List<dynamic>;
      final displaysByUserId = <String, Map<String, dynamic>>{};
      for (final row in displayRows) {
        final display = row as Map<String, dynamic>;
        displaysByUserId[display['id'] as String] = display;
      }

      final ratings =
          data.map((row) {
            final display = displaysByUserId[row['user_id'] as String?];
            return PlaceRating(
              userId: row['user_id'] as String? ?? '',
              rating: row['rating'] as int? ?? 0,
              name: display?['name'] as String? ?? '',
              avatarUrl: display?['avatar_url'] as String? ?? '',
            );
          }).toList();

      return Result.success(ratings);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('평점 조회 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('평점 조회 중 오류 발생: $e'));
    }
  }

  // 평점 등록/수정
  Future<Result<void, Exception>> upsertPlaceRating(
    String placeId,
    int rating,
  ) async {
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      await _client.from('place_ratings').upsert({
        'place_id': placeId,
        'user_id': userId,
        'rating': rating,
      }, onConflict: 'place_id,user_id');

      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('평점 등록 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('평점 등록 중 오류 발생: $e'));
    }
  }

  // 평점 삭제
  Future<Result<void, Exception>> deletePlaceRating(String placeId) async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      await _client
          .from('place_ratings')
          .delete()
          .eq('place_id', placeId)
          .eq('user_id', userId);

      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('평점 삭제 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('평점 삭제 중 오류 발생: $e'));
    }
  }

  // 일정 수정
  Future<Result<void, Exception>> updateSchedule({
    required String id,
    String? title,
    String? description,
    String? startAt,
    String? endAt,
    String? placeId,
    bool clearPlace = false,
    String? status,
    int? sortOrder,
  }) async {
    try {
      final Map<String, dynamic> updates = {};
      if (title != null) updates['title'] = title;
      if (description != null) updates['description'] = description;
      if (startAt != null) updates['start_at'] = startAt;
      if (endAt != null) updates['end_at'] = endAt;
      if (clearPlace || placeId != null) {
        updates['place_id'] = clearPlace ? null : placeId;
      }
      if (status != null) updates['status'] = status;
      if (sortOrder != null) updates['sort_order'] = sortOrder;

      await _client.from('schedules').update(updates).eq('id', id);
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('일정 수정 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('일정 수정 중 오류 발생: $e'));
    }
  }

  // 경비 등록
  Future<Result<void, Exception>> createExpense({
    required String tripId,
    required String? scheduleId,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required double amountBase,
    required String paidBy,
    required String payerType,
    required List<String> splitMembers,
    required String note,
  }) async {
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      final isCommon = payerType == 'shared';
      final memo = jsonEncode({
        'note': note,
        'payerType': isCommon ? 'shared' : 'individual',
        'payMethod': 'cash',
        'isDeposit': false,
        'isRequest': false,
        'usageType': isCommon ? 'shared' : 'individual',
        'paymentType': isCommon ? 'common' : 'personal',
        'splitType': splitMembers.isEmpty ? 'unconfigured' : 'equal',
        'excludedMembers': const <String>[],
        'splits': const <String, double>{},
        'settledSplits': const <String, bool>{},
      });
      final participantBatch = <Map<String, dynamic>>[
        if (splitMembers.isNotEmpty)
          for (final memberId in splitMembers)
            {
              'user_id': memberId,
              'amount': amountBase / splitMembers.length,
              'is_settled': false,
            },
      ];
      final response = await _client.rpc(
        'create_expense_with_participants',
        params: {
          'p_trip_id': tripId,
          'p_schedule_id': scheduleId,
          'p_title': title,
          'p_total_amount': totalAmount,
          'p_currency': currency,
          'p_fx_rate': fxRate,
          'p_paid_by': paidBy,
          'p_expense_date': DateTime.now().toIso8601String().substring(0, 10),
          'p_memo': memo,
          'p_usage_type': isCommon ? 'shared' : 'individual',
          'p_participants': participantBatch,
        },
      );
      if (response is! String || response.isEmpty) {
        return Result.failure(Exception('경비 등록 후 식별자를 받지 못했어요.'));
      }

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('경비 등록 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('경비 등록 중 오류 발생: $e'));
    }
  }

  // 경비 삭제
  Future<Result<void, Exception>> deleteExpense(String expenseId) async {
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final deleted = await _client
          .from('expenses')
          .delete()
          .eq('id', expenseId)
          .select('id');
      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }
      if (deleted.length != 1 || deleted.single['id'] != expenseId) {
        return Result.failure(Exception('경비 삭제 실패: 삭제 대상과 권한을 확인해 주세요.'));
      }
      return const Result.success(null);
    } on PostgrestException {
      return Result.failure(Exception('경비 삭제 실패: 삭제 대상과 권한을 확인해 주세요.'));
    } catch (_) {
      return Result.failure(Exception('경비 삭제 중 오류 발생: 다시 시도해 주세요.'));
    }
  }

  // 새로운 경비 등록
  Future<Result<void, Exception>> createTripExpense({
    required String tripId,
    required String? scheduleId,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required String paidBy,
    required String expenseDate,
    required String memo,
    required String usageType,
    ExpenseVisibility visibility = ExpenseVisibility.trip,
  }) async {
    final notify = _commit(WorkspaceSection.expenses, tripId: tripId);
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      final isPrivate = visibility == ExpenseVisibility.private;
      if (isPrivate &&
          !_isPrivateExpenseIntentValid(
            userId: userId,
            paidBy: paidBy,
            usageType: usageType,
            memo: memo,
            hasChildren: false,
          )) {
        return Result.failure(Exception('비공개 경비 조건이 올바르지 않아요.'));
      }

      await _client.from('expenses').insert({
        'trip_id': tripId,
        'schedule_id': scheduleId,
        'title': title,
        'total_amount': totalAmount,
        'currency': currency,
        'fx_rate': fxRate,
        'paid_by': paidBy,
        'visibility': visibility.name,
        'split_type': 'equal',
        'expense_date': expenseDate,
        'memo': memo,
        'usage_type':
            !isPrivate && usageType == 'private' ? 'individual' : usageType,
        'settlement_status': 'unsplit',
      });

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      notify();
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('경비 등록 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('경비 등록 중 오류 발생: $e'));
    }
  }

  // 경비 수정
  Future<Result<void, Exception>> updateTripExpense({
    required String expenseId,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required String expenseDate,
    required String memo,
    required String usageType,
  }) async {
    final notify = _commit(WorkspaceSection.expenses, expenseId: expenseId);
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final security = await _loadEditableExpense(expenseId, userId);
      if (security == null ||
          (security.visibility == ExpenseVisibility.private &&
              !_isPrivateExpenseIntentValid(
                userId: userId,
                paidBy: security.paidBy,
                usageType: usageType,
                memo: memo,
                hasChildren: false,
              ))) {
        return Result.failure(Exception('경비 수정 권한 또는 조건이 올바르지 않아요.'));
      }
      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      await _client
          .from('expenses')
          .update({
            'title': title,
            'total_amount': totalAmount,
            'currency': currency,
            'fx_rate': fxRate,
            'expense_date': expenseDate,
            'memo': memo,
            'usage_type': usageType,
          })
          .eq('id', expenseId);

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      notify();
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('경비 수정 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('경비 수정 중 오류 발생: $e'));
    }
  }

  Future<Result<void, Exception>> setExpenseVisibility({
    required String expenseId,
    required ExpenseVisibility visibility,
  }) async {
    final notify = _commit(WorkspaceSection.expenses, expenseId: expenseId);
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      await _client.rpc(
        'set_expense_visibility',
        params: {'p_expense_id': expenseId, 'p_visibility': visibility.name},
      );
      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      notify();
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('경비 공개 범위 변경 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('경비 공개 범위 변경 중 오류 발생: $e'));
    }
  }

  // 정산 설정 저장
  Future<Result<void, Exception>> updateExpenseSplits({
    required String expenseId,
    required String splitMode,
    required String memo,
    required Map<String, double> finalSplits,
    required List<String> excludedMembers,
    required Map<String, bool> settledSplits,
  }) async {
    final notify = _commit(WorkspaceSection.expenses, expenseId: expenseId);
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final security = await _loadEditableExpense(expenseId, userId);
      if (security == null ||
          security.visibility == ExpenseVisibility.private) {
        return Result.failure(Exception('비공개 경비에는 정산 참여자를 추가할 수 없어요.'));
      }
      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      await _client
          .from('expenses')
          .update({
            'memo': memo,
            'split_type': splitMode == 'custom' ? 'item' : 'equal',
          })
          .eq('id', expenseId);

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      final existing = await _client
          .from('expense_participants')
          .select('id, user_id')
          .eq('expense_id', expenseId);

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      final existingMap = {
        for (final p in existing as List<dynamic>)
          p['user_id'] as String: p['id'] as String,
      };

      for (final entry in finalSplits.entries) {
        if (!_isCurrentUser(userId)) {
          return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
        }
        final isSettled = settledSplits[entry.key] ?? false;
        if (existingMap.containsKey(entry.key)) {
          await _client
              .from('expense_participants')
              .update({'amount': entry.value, 'is_settled': isSettled})
              .eq('id', existingMap[entry.key]!);
        } else {
          await _client.from('expense_participants').insert({
            'expense_id': expenseId,
            'user_id': entry.key,
            'amount': entry.value,
            'is_settled': isSettled,
          });
        }
      }

      for (final excludedMemberId in excludedMembers) {
        if (!_isCurrentUser(userId)) {
          return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
        }
        if (existingMap.containsKey(excludedMemberId)) {
          await _client
              .from('expense_participants')
              .delete()
              .eq('id', existingMap[excludedMemberId]!);
        }
      }

      notify();
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('정산 설정 저장 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('정산 설정 저장 중 오류 발생: $e'));
    }
  }

  // 수납 완료/취소 상태 토글
  Future<Result<void, Exception>> updateParticipantSettlement({
    required String expenseId,
    required String memberId,
    required bool settled,
    required String memo,
    required String settlementStatus,
  }) async {
    final notify = _commit(WorkspaceSection.expenses, expenseId: expenseId);
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final security = await _loadEditableExpense(expenseId, userId);
      if (security == null ||
          security.visibility == ExpenseVisibility.private) {
        return Result.failure(Exception('비공개 경비에는 정산 참여자가 없어요.'));
      }
      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      await _client
          .from('expenses')
          .update({'memo': memo, 'settlement_status': settlementStatus})
          .eq('id', expenseId);

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      final existing =
          await _client
              .from('expense_participants')
              .select('id')
              .eq('expense_id', expenseId)
              .eq('user_id', memberId)
              .maybeSingle();

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      if (existing != null) {
        await _client
            .from('expense_participants')
            .update({
              'is_settled': settled,
              'settled_at': settled ? DateTime.now().toIso8601String() : null,
            })
            .eq('id', existing['id'] as String);
      }

      notify();
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('수납 상태 업데이트 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('수납 상태 업데이트 중 오류 발생: $e'));
    }
  }

  // 다수 경비 일괄 정산 완료 처리
  Future<Result<void, Exception>> settleExpenses({
    required List<String> expenseIds,
  }) async {
    try {
      final userId = _currentUserIdReader();
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      for (final expenseId in expenseIds) {
        final security = await _loadEditableExpense(expenseId, userId);
        if (security == null ||
            security.visibility == ExpenseVisibility.private) {
          return Result.failure(Exception('비공개 경비는 일괄 정산할 수 없어요.'));
        }
        if (!_isCurrentUser(userId)) {
          return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
        }
      }

      await _client
          .from('expenses')
          .update({'settlement_status': 'settled'})
          .inFilter('id', expenseIds);

      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }

      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('정산 처리 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('정산 처리 중 오류 발생: $e'));
    }
  }

  Future<_ExpenseSecurity?> _loadEditableExpense(
    String expenseId,
    String userId,
  ) async {
    final row =
        await _client
            .from('expenses')
            .select('id, visibility, created_by, paid_by')
            .eq('id', expenseId)
            .maybeSingle();
    if (row is! Map<String, dynamic>) {
      return null;
    }

    final security = _ExpenseSecurity.fromRow(row);
    return security?.createdBy == userId ? security : null;
  }

  bool _isPrivateExpenseIntentValid({
    required String userId,
    required String paidBy,
    required String usageType,
    required String memo,
    required bool hasChildren,
  }) {
    if (paidBy != userId ||
        hasChildren ||
        !const {'individual', 'private'}.contains(usageType.toLowerCase())) {
      return false;
    }

    final memoFields = _decodeExpenseMemoObject(memo);
    if (memoFields == null || memoFields.containsKey('requestStatus')) {
      return false;
    }

    return _isAllowedMemoMarker(memoFields['payerType'], const {
          'individual',
          'personal',
        }) &&
        _isAllowedMemoMarker(memoFields['usageType'], const {
          'individual',
          'private',
        }) &&
        _isAllowedMemoMarker(memoFields['paymentType'], const {
          'individual',
          'personal',
          'private',
        }) &&
        _isFalseOrAbsent(memoFields['isDeposit']) &&
        _isFalseOrAbsent(memoFields['isRequest']);
  }

  Map<String, dynamic>? _decodeExpenseMemoObject(String memo) {
    try {
      final decoded = jsonDecode(memo);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  bool _isAllowedMemoMarker(Object? value, Set<String> allowed) {
    return switch (value) {
      null => true,
      final String marker => allowed.contains(marker.toLowerCase()),
      _ => false,
    };
  }

  bool _isFalseOrAbsent(Object? value) => value == null || value == false;

  // 장소 대표 이미지 업로드
  Future<Result<String, Exception>> uploadPlaceCoverImage({
    required String tripId,
    required String placeId,
    required File file,
    required String originalMemo,
  }) async {
    try {
      final fileExt = file.path.split('.').last;
      final path =
          'trips/$tripId/places/$placeId/${DateTime.now().millisecondsSinceEpoch}.$fileExt';

      await PhotoPipeline.uploadWithoutPlace(
        file,
        (clean) => _client.storage.from('trip-assets').upload(path, clean),
      );

      String newMemo = '';
      if (originalMemo.startsWith('[coverImage:')) {
        newMemo = originalMemo.replaceFirst(
          RegExp(r'^\[coverImage:[^\]]+\]\s*'),
          '[coverImage: $path]\n',
        );
      } else {
        newMemo = '[coverImage: $path]\n$originalMemo';
      }

      await _client.from('places').update({'memo': newMemo}).eq('id', placeId);
      return Result.success(newMemo);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('대표 이미지 DB 업데이트 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('대표 이미지 업로드 중 오류 발생: $e'));
    }
  }

  // 장소 추가 API
  Future<Result<String, Exception>> createPlace({
    required String placeId,
    required String tripId,
    required String name,
    required String address,
    required double lat,
    required double lng,
    required String category,
    required String memo,
  }) async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final response = await _insertOnce('places', {
        'id': placeId,
        'trip_id': tripId,
        'name': name,
        'address': address,
        'lat': lat,
        'lng': lng,
        'category': category,
        'memo': memo,
        'created_by': userId,
      }, author: 'created_by', columns: 'id');
      return Result.success(response['id'] as String);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('장소 등록 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('장소 등록 중 오류 발생: $e'));
    }
  }

  // 일정 추가 API
  Future<Result<void, Exception>> createSchedule({
    required String scheduleId,
    required String tripId,
    required String title,
    required String description,
    required String startAt,
    required int sortOrder,
    required String status,
    required String? placeId,
  }) async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final row = {
        'id': scheduleId,
        'trip_id': tripId,
        'title': title,
        'description': description,
        'start_at': startAt,
        'end_at': startAt,
        'sort_order': sortOrder,
        'created_by': userId,
        'status': status,
        'place_id': placeId,
      };
      try {
        await _client.from('schedules').insert(row);
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow;
        await _ownRow('schedules', row, author: 'created_by', columns: 'id');
      }
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('일정 등록 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('일정 등록 중 오류 발생: $e'));
    }
  }

  // Google Places 검색 API
  Future<Result<List<dynamic>, Exception>> searchGooglePlaces(
    String searchQuery,
  ) async {
    try {
      final session = _client.auth.currentSession;
      if (session == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final response = await _client.functions.invoke(
        'google-places',
        queryParameters: {'action': 'search'},
        body: {'query': searchQuery},
        headers: {'Content-Type': 'application/json'},
      );

      final data = response.data;
      if (data is Map<String, dynamic> && data['results'] is List<dynamic>) {
        final photoHeaders = <String, String>{
          'Authorization': 'Bearer ${session.accessToken}',
          'apikey': Config.supabaseAnonKey,
        };
        final results =
            (data['results'] as List<dynamic>)
                .whereType<Map<String, dynamic>>()
                .map(
                  (item) => <String, dynamic>{
                    ...item,
                    if (item['photoUrl'] is String)
                      '_photoHeaders': photoHeaders,
                  },
                )
                .toList();
        return Result.success(results);
      }
      return const Result.success([]);
    } catch (e) {
      return Result.failure(Exception('구글 장소 검색 중 오류 발생: $e'));
    }
  }

  /// Exchanges stored Google photo names for short-lived signed photo URLs.
  ///
  /// The Edge Function signs each URL for the current user, so a stored
  /// `photoName` can never be turned into a working URL on the client.
  Future<Result<GooglePlacesPhotoUrls, Exception>> signGooglePlacePhotos(
    List<String> photoNames, {
    int width = 800,
  }) async {
    final requested = photoNames.toSet().toList(growable: false);
    if (requested.isEmpty) {
      return const Result.success(GooglePlacesPhotoUrls.empty);
    }
    try {
      final session = _client.auth.currentSession;
      if (session == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }
      final response = await _client.functions.invoke(
        'google-places',
        queryParameters: {'action': 'sign'},
        body: {'names': requested, 'width': width},
        headers: {'Content-Type': 'application/json'},
      );
      final data = response.data;
      if (data is! Map<String, dynamic> || data['photoUrls'] is! Map) {
        return Result.failure(Exception('사진 주소를 발급하지 못했어요.'));
      }
      final urls = <String, String>{};
      (data['photoUrls'] as Map).forEach((key, value) {
        if (key is String && value is String) urls[key] = value;
      });
      return Result.success(
        GooglePlacesPhotoUrls(
          urls: urls,
          headers: <String, String>{
            'Authorization': 'Bearer ${session.accessToken}',
            'apikey': Config.supabaseAnonKey,
          },
        ),
      );
    } catch (e) {
      return Result.failure(Exception('사진 주소 발급 중 오류 발생: $e'));
    }
  }

  /// Atomically hands ownership to an accepted trip member.
  Future<Result<void, Exception>> transferTripOwnership({
    required String tripId,
    required String newOwnerId,
  }) async {
    final notify = _commit(WorkspaceSection.members, tripId: tripId);
    final actorId = _currentUserIdReader();
    if (actorId == null) {
      return Result.failure(Exception('로그인 세션이 만료됐어요.'));
    }

    try {
      final response = await _client.rpc(
        'transfer_trip_ownership',
        params: {'p_trip_id': tripId, 'p_new_owner_id': newOwnerId},
      );
      if (response != newOwnerId) {
        return const Result.failure(TripRemovalFailure.unknown);
      }
      if (!_isCurrentUser(actorId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }
      notify();
      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(
        Exception(switch (e.message) {
          'trip_owner_required' => '여행장만 넘길 수 있어요.',
          'trip_owner_transfer_target_not_accepted' =>
            '지금 함께하는 멤버에게만 넘길 수 있어요.',
          _ => '잠시 후 다시 시도해 주세요.',
        }),
      );
    } catch (_) {
      return const Result.failure(TripRemovalFailure.unknown);
    }
  }

  // 멤버 역할(권한) 수정 API — compare-and-set with row confirmation
  Future<MemberRoleCasResult> compareAndSetMemberRole({
    required String tripId,
    required String userId,
    required String role,
  }) async {
    final notify = _commit(WorkspaceSection.members, tripId: tripId);
    try {
      final row =
          await _client
              .from('trip_members')
              .update({'role': role})
              .eq('trip_id', tripId)
              .eq('user_id', userId)
              .select('user_id,role')
              .maybeSingle();
      if (row != null && row['role'] == role && row['user_id'] == userId) {
        notify();
        return const MemberRoleCasResult.applied();
      }
      // successful-null: row not returned — recheck target
      return const MemberRoleCasResult.needsRecheck();
    } on PostgrestException catch (e) {
      return MemberRoleCasResult.terminal(
        Exception('멤버 역할 수정 실패: ${e.message}'),
      );
    } catch (e) {
      return MemberRoleCasResult.terminal(Exception('멤버 역할 수정 중 오류 발생: $e'));
    }
  }

  /// Reads the current role of a member for reconciliation after ambiguous CAS.
  Future<MemberRoleReadResult> readMemberRole({
    required String tripId,
    required String userId,
  }) async {
    try {
      final row =
          await _client
              .from('trip_members')
              .select('user_id,role')
              .eq('trip_id', tripId)
              .eq('user_id', userId)
              .maybeSingle();
      if (row == null) {
        return const MemberRoleReadResult.missing();
      }
      return MemberRoleReadResult.found(row['role'] as String);
    } on PostgrestException catch (e) {
      return MemberRoleReadResult.terminal(
        Exception('멤버 역할 확인 실패: ${e.message}'),
      );
    } catch (e) {
      return MemberRoleReadResult.terminal(Exception('멤버 역할 확인 중 오류 발생: $e'));
    }
  }

  // 여행 나가기 (멤버 탈퇴)
  Future<Result<void, Exception>> leaveTrip({
    required String tripId,
    required String userId,
  }) async {
    if (!_isCurrentUser(userId)) {
      return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
    }
    try {
      final rows = await _client
          .from('trip_members')
          .delete()
          .eq('trip_id', tripId)
          .eq('user_id', userId)
          .select('user_id');
      if (!_isCurrentUser(userId)) {
        return const Result.failure(TripRemovalFailure.login);
      }
      if (rows.isEmpty) {
        // 앞선 탈퇴의 응답만 끊겼을 수 있다. 본인 행이 사라진 경우만 인정한다.
        final remaining = await _client
            .from('trip_members')
            .select('user_id')
            .eq('trip_id', tripId)
            .eq('user_id', userId);
        if (!_isCurrentUser(userId) || remaining.isNotEmpty) {
          return Result.failure(Exception('여행 나가기 결과를 확인하지 못했어요.'));
        }
      } else if (rows.length != 1 || rows.single['user_id'] != userId) {
        return Result.failure(Exception('여행 나가기 결과를 확인하지 못했어요.'));
      }
      TripPictures.shared?.dropTripLater(tripId);
      return const Result.success(null);
    } on PostgrestException catch (error) {
      if (error.message == 'trip_must_have_exactly_one_owner') {
        return const Result.failure(TripRemovalFailure.owner);
      }
      if (error.code == '42501') {
        return const Result.failure(TripRemovalFailure.permission);
      }
      return const Result.failure(TripRemovalFailure.unknown);
    } catch (_) {
      return const Result.failure(TripRemovalFailure.unknown);
    }
  }

  Future<Result<void, Exception>> removeMember({
    required String tripId,
    required String userId,
  }) async {
    final notify = _commit(WorkspaceSection.members, tripId: tripId);
    try {
      final rows = await _client
          .from('trip_members')
          .delete()
          .eq('trip_id', tripId)
          .eq('user_id', userId)
          .select('user_id');
      if (rows.length != 1 || rows.single['user_id'] != userId) {
        return const Result.failure(TripRemovalFailure.unknown);
      }
      notify();
      return const Result.success(null);
    } on PostgrestException {
      return Result.failure(Exception('잠시 후 다시 시도해 주세요.'));
    } catch (_) {
      return const Result.failure(TripRemovalFailure.unknown);
    }
  }

  Future<Result<void, Exception>> deleteTrip(String tripId) async {
    final userId = _currentUserIdReader();
    if (userId == null) {
      return const Result.failure(TripRemovalFailure.login);
    }

    try {
      final response = await _client.functions.invoke(
        'delete-trip-private',
        body: {
          'action': 'delete_trip',
          'tripId': tripId,
          'idempotencyKey': tripId,
        },
      );
      if (!isCompletedLifecycleResponse(response.data)) {
        return Result.failure(Exception('여행 삭제를 완료하지 못했어요.'));
      }
      if (!_isCurrentUser(userId)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }
      return const Result.success(null);
    } on FunctionException catch (error) {
      return Result.failure(switch (error.status) {
        401 => TripRemovalFailure.login,
        403 => TripRemovalFailure.permission,
        404 => TripRemovalFailure.unavailable,
        _ => TripRemovalFailure.unknown,
      });
    } catch (_) {
      return const Result.failure(TripRemovalFailure.unknown);
    }
  }

  // 위시리스트 장소 및 일정 추가
  Future<Result<void, Exception>> addWishlistPlace({
    required String tripId,
    required String name,
    required String address,
    required String category,
    required String memo,
    required double lat,
    required double lng,
  }) async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) {
        return Result.failure(Exception('로그인 세션이 만료됐어요.'));
      }

      // 1. place 등록
      final placeRow =
          await _client
              .from('places')
              .insert({
                'trip_id': tripId,
                'name': name,
                'address': address.isEmpty ? null : address,
                'lat': lat,
                'lng': lng,
                'category': category,
                'memo': memo.isEmpty ? null : memo,
                'is_wishlist': true,
                'created_by': userId,
              })
              .select('id')
              .single();

      final newPlaceId = placeRow['id'] as String;

      // 2. start_date 조회
      final tripRow =
          await _client
              .from('trips')
              .select('start_date')
              .eq('id', tripId)
              .single();
      final startDate = tripRow['start_date'] as String;
      final startAt = '${startDate}T00:00:00+09:00';

      // 3. schedule 등록 (status: wishlist)
      final desc = jsonEncode({'memo': memo, 'links': const []});
      await _client.from('schedules').insert({
        'trip_id': tripId,
        'place_id': newPlaceId,
        'title': name,
        'description': desc,
        'start_at': startAt,
        'end_at': startAt,
        'sort_order': 1,
        'created_by': userId,
        'status': 'wishlist',
      });

      return const Result.success(null);
    } on PostgrestException catch (e) {
      return Result.failure(Exception('장소 추가 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('장소 추가 중 오류 발생: $e'));
    }
  }
}

class _ExpenseSecurity {
  const _ExpenseSecurity({
    required this.createdBy,
    required this.paidBy,
    required this.visibility,
  });

  final String createdBy;
  final String paidBy;
  final ExpenseVisibility visibility;

  static _ExpenseSecurity? fromRow(Map<String, dynamic> row) {
    final createdBy = row['created_by'];
    final paidBy = row['paid_by'];
    final visibility = switch (row['visibility']) {
      'trip' => ExpenseVisibility.trip,
      'private' => ExpenseVisibility.private,
      _ => null,
    };
    if (createdBy is! String ||
        createdBy.isEmpty ||
        paidBy is! String ||
        paidBy.isEmpty ||
        visibility == null) {
      return null;
    }

    return _ExpenseSecurity(
      createdBy: createdBy,
      paidBy: paidBy,
      visibility: visibility,
    );
  }
}

/// profiles.avatar_url 에 저장된 값을 storage object path 로 정규화한다.
/// Legacy public URL 형식의 아바타 주소라도 스토리지 상대 경로로 파싱해 줍니다.
String? normalizeAvatarPath(String? stored) {
  if (stored == null || stored.isEmpty) return null;
  const marker = "/trip-assets/";
  final markerIndex = stored.indexOf(marker);
  if (markerIndex != -1) {
    final path = stored.substring(markerIndex + marker.length).split("?").first;
    return path.isNotEmpty ? path : null;
  }
  if (stored.startsWith("http")) {
    return null;
  }
  return stored;
}

/// Outcome of a compare-and-set member role mutation.
sealed class MemberRoleCasResult {
  const MemberRoleCasResult();

  /// Update returned exactly one row with the requested role.
  const factory MemberRoleCasResult.applied() = MemberRoleCasApplied;

  /// Update returned null — target must be rechecked.
  const factory MemberRoleCasResult.needsRecheck() = MemberRoleCasNeedsRecheck;

  /// RLS/network/auth failure — terminal, no retry.
  const factory MemberRoleCasResult.terminal(Exception error) =
      MemberRoleCasTerminal;
}

final class MemberRoleCasApplied extends MemberRoleCasResult {
  const MemberRoleCasApplied();
}

final class MemberRoleCasNeedsRecheck extends MemberRoleCasResult {
  const MemberRoleCasNeedsRecheck();
}

final class MemberRoleCasTerminal extends MemberRoleCasResult {
  const MemberRoleCasTerminal(this.error);

  final Exception error;
}

/// Outcome of reading a member's current role for reconciliation.
sealed class MemberRoleReadResult {
  const MemberRoleReadResult();

  const factory MemberRoleReadResult.found(String role) = MemberRoleReadFound;

  /// Target row absent — member missing or invisible.
  const factory MemberRoleReadResult.missing() = MemberRoleReadMissing;

  /// Read failed — terminal.
  const factory MemberRoleReadResult.terminal(Exception error) =
      MemberRoleReadTerminal;
}

final class MemberRoleReadFound extends MemberRoleReadResult {
  const MemberRoleReadFound(this.role);

  final String role;
}

final class MemberRoleReadMissing extends MemberRoleReadResult {
  const MemberRoleReadMissing();
}

final class MemberRoleReadTerminal extends MemberRoleReadResult {
  const MemberRoleReadTerminal(this.error);

  final Exception error;
}

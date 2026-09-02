import 'dart:convert';
import 'dart:io';

const _projectRef = 'cxtswiucbejfbiycotss';
const _baseUrl = 'https://$_projectRef.supabase.co';
const _ownerEmail = 'portfolio@moyeo-demo.app';
const _mateEmail = 'portfolio.mate@moyeo-demo.app';
const _viewerEmail = 'portfolio.viewer@moyeo-demo.app';

Future<void> main() async {
  final password = Platform.environment['MOYEO_DEMO_PASSWORD'];
  if (password == null || password.length < 12) {
    stderr.writeln('MOYEO_DEMO_PASSWORD must contain at least 12 characters.');
    exitCode = 64;
    return;
  }

  final serviceKey = await _loadServiceRoleKey();
  final ownerId = await _ensureUser(
    serviceKey: serviceKey,
    email: _ownerEmail,
    password: password,
    name: '모여행 데모',
  );
  final mateId = await _ensureUser(
    serviceKey: serviceKey,
    email: _mateEmail,
    password: '$password-mate',
    name: '서윤',
  );
  final viewerId = await _ensureUser(
    serviceKey: serviceKey,
    email: _viewerEmail,
    password: '$password-viewer',
    name: '민준',
  );

  await _upsert(serviceKey, 'profiles', [
    _profile(ownerId, _ownerEmail, '모여행 데모'),
    _profile(mateId, _mateEmail, '서윤'),
    _profile(viewerId, _viewerEmail, '민준'),
  ]);
  await _seedTrips(serviceKey, ownerId, mateId, viewerId);

  stdout.writeln('Portfolio demo data is ready for $_ownerEmail.');
}

Map<String, Object> _profile(String id, String email, String name) => {
  'id': id,
  'email': email,
  'name': name,
  'base_currency': 'KRW',
};

Future<String> _loadServiceRoleKey() async {
  final result = await Process.run('supabase', [
    'projects',
    'api-keys',
    '--project-ref',
    _projectRef,
    '-o',
    'json',
  ]);
  if (result.exitCode != 0) {
    throw StateError('Unable to read Supabase project API keys.');
  }
  final decoded = jsonDecode(result.stdout as String);
  if (decoded is! List) {
    throw const FormatException('Unexpected Supabase API key response.');
  }
  for (final entry in decoded.whereType<Map<String, dynamic>>()) {
    if (entry['id'] == 'service_role' && entry['api_key'] is String) {
      return entry['api_key'] as String;
    }
  }
  throw StateError('service_role key was not found.');
}

Future<String> _ensureUser({
  required String serviceKey,
  required String email,
  required String password,
  required String name,
}) async {
  final users = await _request(
    serviceKey,
    'GET',
    '/auth/v1/admin/users?page=1&per_page=1000',
  );
  if (users is Map<String, dynamic> && users['users'] is List) {
    for (final user
        in (users['users'] as List).whereType<Map<String, dynamic>>()) {
      if (user['email'] == email && user['id'] is String) {
        final id = user['id'] as String;
        await _request(
          serviceKey,
          'PUT',
          '/auth/v1/admin/users/$id',
          body: {
            'password': password,
            'email_confirm': true,
            'user_metadata': {'name': name, 'full_name': name},
          },
        );
        return id;
      }
    }
  }

  final created = await _request(
    serviceKey,
    'POST',
    '/auth/v1/admin/users',
    body: {
      'email': email,
      'password': password,
      'email_confirm': true,
      'user_metadata': {'name': name, 'full_name': name},
    },
  );
  if (created is Map<String, dynamic> && created['id'] is String) {
    return created['id'] as String;
  }
  throw StateError('Supabase did not return an id for $email.');
}

Future<void> _seedTrips(
  String key,
  String ownerId,
  String mateId,
  String viewerId,
) async {
  const tokyoTrip = '90000000-0000-4000-8000-000000000001';
  const osakaTrip = '90000000-0000-4000-8000-000000000002';
  const jejuTrip = '90000000-0000-4000-8000-000000000003';
  const tsukiji = '91000000-0000-4000-8000-000000000001';
  const asakusa = '91000000-0000-4000-8000-000000000002';
  const shibuya = '91000000-0000-4000-8000-000000000003';
  const teamlab = '91000000-0000-4000-8000-000000000004';
  const breakfast = '92000000-0000-4000-8000-000000000001';
  const temple = '92000000-0000-4000-8000-000000000002';
  const skyline = '92000000-0000-4000-8000-000000000003';
  const wishlist = '92000000-0000-4000-8000-000000000004';
  const dinnerExpense = '93000000-0000-4000-8000-000000000001';
  const metroExpense = '93000000-0000-4000-8000-000000000002';

  await _upsert(key, 'trips', [
    {
      'id': tokyoTrip,
      'title': '가을 도쿄, 함께 걷는 4일',
      'start_date': '2026-09-10',
      'end_date': '2026-09-13',
      'description': jsonEncode({
        'country': '일본',
        'city': '도쿄',
        'coverImageUrl':
            'https://images.unsplash.com/photo-1540959733332-eab4deabeeaf?w=1400',
        'treasurerId': ownerId,
      }),
      'base_currency': 'KRW',
      'created_by': ownerId,
    },
    {
      'id': osakaTrip,
      'title': '오사카 미식 여행',
      'start_date': '2026-05-02',
      'end_date': '2026-05-05',
      'description': jsonEncode({'country': '일본', 'city': '오사카'}),
      'base_currency': 'KRW',
      'created_by': ownerId,
    },
    {
      'id': jejuTrip,
      'title': '제주 봄 드라이브',
      'start_date': '2026-03-14',
      'end_date': '2026-03-16',
      'description': jsonEncode({'country': '대한민국', 'city': '제주'}),
      'base_currency': 'KRW',
      'created_by': ownerId,
    },
  ]);
  await _upsert(key, 'trip_members', [
    _membership('94000000-0000-4000-8000-000000000001', tokyoTrip, ownerId, 'owner'),
    _membership('94000000-0000-4000-8000-000000000002', tokyoTrip, mateId, 'editor'),
    _membership('94000000-0000-4000-8000-000000000003', tokyoTrip, viewerId, 'viewer'),
    _membership('94000000-0000-4000-8000-000000000004', osakaTrip, ownerId, 'owner'),
    _membership('94000000-0000-4000-8000-000000000005', jejuTrip, ownerId, 'owner'),
  ]);
  await _upsert(key, 'places', [
    _place(tsukiji, tokyoTrip, ownerId, '츠키지 장외시장', 'restaurant', 35.6655, 139.7707),
    _place(asakusa, tokyoTrip, ownerId, '센소지', 'landmark', 35.7148, 139.7967),
    _place(shibuya, tokyoTrip, ownerId, '시부야 스카이', 'landmark', 35.6584, 139.7016),
    {..._place(teamlab, tokyoTrip, ownerId, 'teamLab Borderless', 'landmark', 35.6605, 139.7293), 'is_wishlist': true},
  ]);
  await _upsert(key, 'schedules', [
    _schedule(breakfast, tokyoTrip, tsukiji, ownerId, '시장 아침 산책과 스시', '2026-09-10T09:00:00+09:00', 0),
    _schedule(temple, tokyoTrip, asakusa, ownerId, '센소지와 나카미세 거리', '2026-09-10T13:00:00+09:00', 1),
    _schedule(skyline, tokyoTrip, shibuya, ownerId, '시부야 스카이 야경', '2026-09-10T18:30:00+09:00', 2),
    {..._schedule(wishlist, tokyoTrip, teamlab, ownerId, 'teamLab Borderless', '2026-09-11T15:00:00+09:00', 3), 'status': 'wishlist'},
  ]);
  await _upsert(key, 'schedule_votes', [
    {'id': '95000000-0000-4000-8000-000000000001', 'trip_id': tokyoTrip, 'schedule_id': wishlist, 'user_id': ownerId, 'vote': true},
    {'id': '95000000-0000-4000-8000-000000000002', 'trip_id': tokyoTrip, 'schedule_id': wishlist, 'user_id': mateId, 'vote': true},
  ]);
  await _upsert(key, 'expenses', [
    _expense(dinnerExpense, tokyoTrip, ownerId, '긴자 저녁 식사', 16800, 'JPY', '2026-09-10', 'shared'),
    _expense(metroExpense, tokyoTrip, mateId, '도쿄 메트로 패스', 2400, 'JPY', '2026-09-10', 'individual'),
  ]);
  await _upsert(key, 'expense_participants', [
    _participant('96000000-0000-4000-8000-000000000001', dinnerExpense, ownerId, 5600),
    _participant('96000000-0000-4000-8000-000000000002', dinnerExpense, mateId, 5600),
    _participant('96000000-0000-4000-8000-000000000003', dinnerExpense, viewerId, 5600),
  ]);
  await _upsert(key, 'shopping_items', [
    _shopping('97000000-0000-4000-8000-000000000001', tokyoTrip, ownerId, '가족 선물용 말차 과자', 'gift', 2200),
    _shopping('97000000-0000-4000-8000-000000000002', tokyoTrip, ownerId, '여행 엽서', 'souvenir', 800),
  ]);
  await _upsert(key, 'photos', [
    _photo('98000000-0000-4000-8000-000000000001', tokyoTrip, ownerId, breakfast, 'https://images.unsplash.com/photo-1554797589-7241bb691973?w=900'),
    _photo('98000000-0000-4000-8000-000000000002', tokyoTrip, mateId, temple, 'https://images.unsplash.com/photo-1528360983277-13d401cdc186?w=900'),
    _photo('98000000-0000-4000-8000-000000000003', tokyoTrip, ownerId, skyline, 'https://images.unsplash.com/photo-1542051841857-5f90071e7989?w=900'),
  ]);
}

Map<String, Object> _membership(String id, String trip, String user, String role) =>
    {'id': id, 'trip_id': trip, 'user_id': user, 'role': role, 'status': 'accepted'};

Map<String, Object> _place(String id, String trip, String user, String name, String category, double lat, double lng) =>
    {'id': id, 'trip_id': trip, 'created_by': user, 'name': name, 'category': category, 'lat': lat, 'lng': lng, 'is_wishlist': false};

Map<String, Object> _schedule(String id, String trip, String place, String user, String title, String startAt, int order) =>
    {'id': id, 'trip_id': trip, 'place_id': place, 'created_by': user, 'title': title, 'description': '', 'start_at': startAt, 'sort_order': order, 'status': 'confirmed'};

Map<String, Object> _expense(String id, String trip, String user, String title, int amount, String currency, String date, String usageType) =>
    {'id': id, 'trip_id': trip, 'created_by': user, 'paid_by': user, 'title': title, 'total_amount': amount, 'currency': currency, 'fx_rate': 9.1, 'split_type': 'equal', 'expense_date': date, 'settlement_status': 'unsplit', 'usage_type': usageType, 'visibility': 'trip'};

Map<String, Object> _participant(String id, String expense, String user, int amount) =>
    {'id': id, 'expense_id': expense, 'user_id': user, 'amount': amount, 'is_settled': false};

Map<String, Object> _shopping(String id, String trip, String user, String name, String category, int price) =>
    {'id': id, 'trip_id': trip, 'created_by': user, 'name': name, 'category': category, 'target_price': price, 'currency': 'JPY', 'is_purchased': false};

Map<String, Object> _photo(String id, String trip, String user, String schedule, String url) =>
    {'id': id, 'trip_id': trip, 'uploaded_by': user, 'schedule_id': schedule, 'thumbnail_url': url, 'compressed_url': url, 'taken_at': '2026-09-10T12:00:00+09:00', 'file_size': 0, 'width': 1200, 'height': 900};

Future<void> _upsert(String key, String table, List<Map<String, Object>> rows) async {
  await _request(
    key,
    'POST',
    '/rest/v1/$table?on_conflict=id',
    body: rows,
    prefer: 'resolution=merge-duplicates,return=minimal',
  );
}

Future<Object?> _request(
  String key,
  String method,
  String path, {
  Object? body,
  String? prefer,
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, Uri.parse('$_baseUrl$path'));
    request.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $key')
      ..set('apikey', key)
      ..set(HttpHeaders.contentTypeHeader, 'application/json');
    if (prefer != null) request.headers.set('Prefer', prefer);
    if (body != null) request.add(utf8.encode(jsonEncode(body)));
    final response = await request.close();
    final responseBody = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        '$method $path failed (${response.statusCode}): $responseBody',
      );
    }
    return responseBody.isEmpty ? null : jsonDecode(responseBody);
  } finally {
    client.close(force: true);
  }
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _base = TripWorkspace(
  trip: Trip(
    id: 'trip', title: 'trip', startDate: '2026-09-01', endDate: '2026-09-02',
    description: '', baseCurrency: 'USD',
  ),
  members: [], places: [], schedules: [], expenses: [], photos: [],
  scheduleVotes: [], shoppingItems: [],
);

TripRepository _repository(List<Object> Function(Uri) respond) {
  final client = SupabaseClient(
    'http://127.0.0.1',
    'fixture',
    accessToken: () async => 'fixture',
    httpClient: MockClient((request) async => http.Response(
      jsonEncode(respond(request.url)), 200, request: request,
      headers: {'content-type': 'application/json'},
    )),
  );
  addTearDown(client.dispose);
  return TripRepository(client: client, currentUserIdReader: () => 'owner');
}

Map<String, Object?> _row(int index, Object? target, Object? actual) => {
  'id': '$index', 'trip_id': 'trip', 'created_by': 'owner', 'name': 'item',
  'created_at': 'same', 'updated_at': 'v$index', 'currency': 'USD',
  'target_price': target, 'actual_price': actual,
};

TripWorkspace _ok(Result<TripWorkspace, Exception> result) =>
    result.when(success: (value) => value, failure: (error) => throw error);

void main() {
  const shopping = {WorkspaceSection.shopping};
  for (final repeated in [false, true]) {
    test('shopping overlap version change, repeated=$repeated', () async {
      final offsets = <int>[];
      var version = 0;
      final repo = _repository((uri) {
        final offset = int.parse(uri.queryParameters['offset']!);
        offsets.add(offset);
        if (offset == 249 && (version == 0 || repeated)) version++;
        if (offsets.length > 4) fail('unexpected extra page: $offsets');
        return [
          for (var i = offset; i < offset + 250 && i < 251; i++)
            {
              ..._row(i, version == 0 ? '250.05' : null, null),
              'updated_at': 'version$version',
            },
        ];
      });
      final result = await repo.getWorkspaceSections('trip', shopping, base: _base);
      expect(offsets, [0, 249, 0, 249]);
      if (repeated) {
        expect(result, isA<Failure>());
      } else {
        final items = _ok(result).shoppingItems;
        expect(items.map((row) => row.id), [for (var i = 0; i < 251; i++) '$i']);
        expect(items.every((row) => row.updatedAt == 'version1' &&
            row.targetPriceText == null && row.targetPrice == null), isTrue);
      }
    });
  }

  test('bounded-pages keeps both exact prices on the original 1001 rows', () async {
    final calls = <Uri>[];
    final repo = _repository((uri) {
      calls.add(uri);
      if (uri.pathSegments.last == 'photos') return [];
      final query = uri.queryParameters;
      final offset = int.parse(query['offset']!);
      final limit = int.parse(query['limit']!);
      final columns = query['select']!.split(',');
      Object price(String column, String text) =>
          columns.contains('$column::text') ? text : double.parse(text);
      return [
        for (var i = offset; i < offset + limit && i < 1001; i++)
          _row(i, price('target_price', '${9007199254740993 + i}.10'),
              price('actual_price', '${9007199254740993 + i}.11')),
      ];
    });
    final loaded = _ok(await repo.getWorkspaceSections('trip', shopping, base: _base));
    expect(calls.map((u) => u.queryParameters['offset']), ['0', '249', '498', '747', '996']);
    expect(loaded.shoppingItems, hasLength(1001));
    final cached = TripWorkspace.fromJson(jsonDecode(jsonEncode(loaded)));
    expect(cached, loaded);
    for (final (i, item) in cached.shoppingItems.indexed) {
      final json = item.toJson();
      expect(json['targetPriceText'], '${9007199254740993 + i}.10',
          reason: 'select=${calls.first.queryParameters['select']} legacy=${item.targetPrice}');
      expect(json['actualPriceText'], '${9007199254740993 + i}.11');
      expect(item.updatedAt, 'v$i');
    }
    for (final uri in calls) {
      expect(uri.pathSegments.last, 'shopping_items');
      final columns = uri.queryParameters['select']!.split(',');
      expect(columns.where((c) => c.contains('price') || c == '*'),
          unorderedEquals(['target_price::text', 'actual_price::text']));
    }
    calls.clear();
    final photos = _ok(await repo.getWorkspaceSections(
      'trip', {WorkspaceSection.photos}, base: loaded,
    ));
    expect(calls.single.pathSegments.last, 'photos');
    expect(photos.shoppingItems, loaded.shoppingItems);
  });

  test('legacy numeric and absent prices do not manufacture exact text', () async {
    final repo = _repository((_) => [_row(0, 12.5, null)]);
    final item = _ok(await repo.getWorkspaceSections('trip', shopping, base: _base))
        .shoppingItems.single;
    expect(item.targetPrice, 12.5);
    expect(item.actualPrice, isNull);
    final legacy = item.toJson()..remove('targetPriceText')..remove('actualPriceText');
    expect(ShoppingItem.fromJson(legacy), item);
    expect(item.toJson()['targetPriceText'], isNull);
    expect(item.toJson()['actualPriceText'], isNull);
  });

  test('malformed price fails the read and the next read can recover', () async {
    var value = '1e3';
    final repo = _repository((_) => [_row(0, null, value)]);
    expect(await repo.getWorkspaceSections('trip', shopping, base: _base), isA<Failure>());
    value = '10.2500';
    final item = _ok(await repo.getWorkspaceSections('trip', shopping, base: _base))
        .shoppingItems.single;
    expect(item.actualPrice, 10.25);
    expect(item.toJson()['actualPriceText'], '10.2500');
    expect(item.targetPriceText, isNull);
    expect(item.copyWith(name: 'changed').actualPriceText, '10.2500');
    expect(item.copyWith(actualPriceText: null), isNot(item));
  });

  test('generation change stops the next shopping page', () async {
    var calls = 0;
    final repo = _repository((_) {
      calls++;
      return List.generate(250, (i) => _row(i, null, null));
    });
    expect(await repo.getWorkspaceSections(
      'trip', shopping, base: _base, current: () => calls == 0,
    ), isA<Failure>());
    expect(calls, 1);
  });
}

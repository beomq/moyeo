import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/datasources/apple_profile_name_writer.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('AppleProfileNameWriter', () {
    test(
      '[RED:apple_native_auth_missing] skips blank Apple names without reading or writing',
      () async {
        // Given
        final store = _FakeStore(readActions: []);
        final writer = AppleProfileNameWriter(store: store);

        // When
        final result = await writer.writeNameIfMissing(
          userId: 'user-1',
          givenName: ' ',
          familyName: '\t',
        );

        // Then
        expect(result, AppleProfileNameWriteOutcome.skippedNoAppleName);
        expect(store.readUserIds, isEmpty);
        expect(store.commands, isEmpty);
      },
    );

    test(
      'treats an invisible profile as a terminal non-writing skip',
      () async {
        // Given
        final store = _FakeStore(readActions: [() async => null]);
        final writer = AppleProfileNameWriter(store: store);

        // When
        final result = await _write(writer);

        // Then
        expect(
          result,
          AppleProfileNameWriteOutcome.skippedProfileMissingOrInvisible,
        );
        expect(store.readUserIds, ['user-1']);
        expect(store.commands, isEmpty);
      },
    );

    test(
      'keeps a nonblank profile name and returns a read warning safely',
      () async {
        // Given
        final existingStore = _FakeStore(
          readActions: [
            () async => const AppleProfileNameRecord(name: 'Existing Name'),
          ],
        );
        final failedStore = _FakeStore(
          readActions: [
            () => Future<AppleProfileNameRecord?>.error(
              StateError('read failed'),
            ),
          ],
        );

        // When
        final existingResult = await _write(
          AppleProfileNameWriter(store: existingStore),
        );
        final failedResult = await _write(
          AppleProfileNameWriter(store: failedStore),
        );

        // Then
        expect(existingResult, AppleProfileNameWriteOutcome.preservedNonBlank);
        expect(existingStore.commands, isEmpty);
        expect(failedResult, AppleProfileNameWriteOutcome.warningReadFailed);
        expect(failedStore.commands, isEmpty);
      },
    );

    test(
      'fills a null name with a trimmed Apple name through one CAS',
      () async {
        // Given
        final store = _FakeStore(
          readActions: [() async => const AppleProfileNameRecord(name: null)],
          compareAndSetActions: [(command) async => true],
        );
        final writer = AppleProfileNameWriter(store: store);

        // When
        final result = await writer.writeNameIfMissing(
          userId: 'user-1',
          givenName: ' Jisu ',
          familyName: ' Kim ',
        );

        // Then
        expect(result, AppleProfileNameWriteOutcome.filled);
        expect(store.commands, [
          const AppleProfileNameCompareAndSet(
            userId: 'user-1',
            observedName: null,
            replacement: 'Jisu Kim',
          ),
        ]);
      },
    );

    test(
      'uses the exact observed whitespace name in the one permitted CAS',
      () async {
        // Given
        final store = _FakeStore(
          readActions: [() async => const AppleProfileNameRecord(name: ' \t ')],
          compareAndSetActions: [(command) async => true],
        );
        final writer = AppleProfileNameWriter(store: store);

        // When
        final result = await _write(writer);

        // Then
        expect(result, AppleProfileNameWriteOutcome.filled);
        expect(store.commands.single.observedName, ' \t ');
        expect(store.commands.single.replacement, 'Jisu Kim');
      },
    );

    test(
      'does not retry a failed CAS and classifies concurrent outcomes',
      () async {
        // Given
        final concurrentStore = _FakeStore(
          readActions: [
            () async => const AppleProfileNameRecord(name: null),
            () async => const AppleProfileNameRecord(name: 'Concurrent Name'),
          ],
          compareAndSetActions: [(command) async => false],
        );
        final missingStore = _FakeStore(
          readActions: [
            () async => const AppleProfileNameRecord(name: null),
            () async => null,
          ],
          compareAndSetActions: [(command) async => false],
        );
        final blankStore = _FakeStore(
          readActions: [
            () async => const AppleProfileNameRecord(name: null),
            () async => const AppleProfileNameRecord(name: '  '),
          ],
          compareAndSetActions: [(command) async => false],
        );

        // When
        final concurrentResult = await _write(
          AppleProfileNameWriter(store: concurrentStore),
        );
        final missingResult = await _write(
          AppleProfileNameWriter(store: missingStore),
        );
        final blankResult = await _write(
          AppleProfileNameWriter(store: blankStore),
        );

        // Then
        expect(
          concurrentResult,
          AppleProfileNameWriteOutcome.preservedConcurrentWrite,
        );
        expect(
          missingResult,
          AppleProfileNameWriteOutcome.warningReconcileMissingOrInvisible,
        );
        expect(
          blankResult,
          AppleProfileNameWriteOutcome.warningReconcileStillBlank,
        );
        for (final store in [concurrentStore, missingStore, blankStore]) {
          expect(store.commands, hasLength(1));
          expect(store.readUserIds, hasLength(2));
        }
      },
    );

    test(
      'returns write and reconciliation warnings without throwing',
      () async {
        // Given
        final writeFailureStore = _FakeStore(
          readActions: [() async => const AppleProfileNameRecord(name: null)],
          compareAndSetActions: [
            (command) => Future<bool>.error(StateError('write failed')),
          ],
        );
        final reconcileFailureStore = _FakeStore(
          readActions: [
            () async => const AppleProfileNameRecord(name: null),
            () => Future<AppleProfileNameRecord?>.error(
              StateError('read failed'),
            ),
          ],
          compareAndSetActions: [(command) async => false],
        );

        // When
        final writeResult = await _write(
          AppleProfileNameWriter(store: writeFailureStore),
        );
        final reconcileResult = await _write(
          AppleProfileNameWriter(store: reconcileFailureStore),
        );

        // Then
        expect(writeResult, AppleProfileNameWriteOutcome.warningWriteFailed);
        expect(
          reconcileResult,
          AppleProfileNameWriteOutcome.warningReconcileFailed,
        );
        expect(writeFailureStore.readUserIds, hasLength(1));
        expect(reconcileFailureStore.commands, hasLength(1));
      },
    );

    test('bounds exactly one reconciliation read to five seconds', () {
      // Given
      fakeAsync((async) {
        final pendingRead = Completer<AppleProfileNameRecord?>();
        final store = _FakeStore(
          readActions: [
            () async => const AppleProfileNameRecord(name: null),
            () => pendingRead.future,
          ],
          compareAndSetActions: [(command) async => false],
        );
        final writer = AppleProfileNameWriter(store: store);
        AppleProfileNameWriteOutcome? result;

        // When
        writer
            .writeNameIfMissing(
              userId: 'user-1',
              givenName: 'Jisu',
              familyName: 'Kim',
            )
            .then((value) => result = value);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 4, milliseconds: 999));
        async.flushMicrotasks();

        // Then
        expect(result, isNull);
        expect(store.readUserIds, hasLength(2));
        expect(store.commands, hasLength(1));

        // When
        async.elapse(const Duration(milliseconds: 1));
        async.flushMicrotasks();

        // Then
        expect(result, AppleProfileNameWriteOutcome.warningReconcileFailed);
      });
    });
  });

  group('SupabaseAppleProfileNameStore', () {
    test('reads only id and name and uses a null CAS filter', () async {
      // Given
      final transport = _RecordingHttpClient([
        const {'id': 'user-1', 'name': null},
        const {'id': 'user-1'},
      ]);
      final client = _client(transport);
      addTearDown(client.dispose);
      final store = SupabaseAppleProfileNameStore(client);

      // When
      final profile = await store.readProfileName('user-1');
      final filled = await store.compareAndSetName(
        const AppleProfileNameCompareAndSet(
          userId: 'user-1',
          observedName: null,
          replacement: 'Jisu Kim',
        ),
      );

      // Then
      expect(profile, const AppleProfileNameRecord(name: null));
      expect(filled, isTrue);
      final readRequest = transport.requests.first;
      expect(readRequest.method, 'GET');
      expect(readRequest.url.queryParameters['select'], 'id,name');
      expect(readRequest.url.queryParameters['id'], 'eq.user-1');
      final writeRequest = transport.requests.last;
      expect(writeRequest.method, 'PATCH');
      expect(writeRequest.url.queryParameters['id'], 'eq.user-1');
      expect(writeRequest.url.queryParameters['name'], 'is.null');
      expect(writeRequest.url.queryParameters['select'], 'id');
      expect(jsonDecode(writeRequest.body), {'name': 'Jisu Kim'});
    });

    test(
      'treats a malformed initial profile response as a read warning',
      () async {
        // Given
        final transport = _RecordingHttpClient([
          const {'id': 'user-1', 'name': 7},
        ]);
        final client = _client(transport);
        addTearDown(client.dispose);
        final writer = AppleProfileNameWriter(
          store: SupabaseAppleProfileNameStore(client),
        );

        // When
        final result = await _write(writer);

        // Then
        expect(result, AppleProfileNameWriteOutcome.warningReadFailed);
        expect(transport.requests, hasLength(1));
        expect(transport.requests.single.method, 'GET');
      },
    );

    test('returns false when a concrete CAS updates no row', () async {
      // Given
      final transport = _RecordingHttpClient([
        const _HttpResponse({
          'code': 'PGRST116',
          'details': 'Results contain 0 rows',
          'hint': null,
          'message': 'JSON object requested, multiple (or no) rows returned',
        }, statusCode: 406),
      ]);
      final client = _client(transport);
      addTearDown(client.dispose);
      final store = SupabaseAppleProfileNameStore(client);

      // When
      final filled = await store.compareAndSetName(
        const AppleProfileNameCompareAndSet(
          userId: 'user-1',
          observedName: null,
          replacement: 'Jisu Kim',
        ),
      );

      // Then
      expect(filled, isFalse);
      expect(transport.requests.single.method, 'PATCH');
    });

    test(
      'does one reconciliation read after a zero-row CAS and never writes again',
      () async {
        // Given
        final transport = _RecordingHttpClient([
          const {'id': 'user-1', 'name': null},
          const _HttpResponse({
            'code': 'PGRST116',
            'details': 'Results contain 0 rows',
            'hint': null,
            'message': 'JSON object requested, multiple (or no) rows returned',
          }, statusCode: 406),
          const {'id': 'user-1', 'name': 7},
        ]);
        final client = _client(transport);
        addTearDown(client.dispose);
        final writer = AppleProfileNameWriter(
          store: SupabaseAppleProfileNameStore(client),
        );

        // When
        final result = await _write(writer);

        // Then
        expect(result, AppleProfileNameWriteOutcome.warningReconcileFailed);
        expect(transport.requests.map((request) => request.method), [
          'GET',
          'PATCH',
          'GET',
        ]);
      },
    );

    test(
      'reconciles when current PostgREST reports a zero-row CAS as PGRST116',
      () async {
        // Given
        final transport = _RecordingHttpClient([
          const {'id': 'user-1', 'name': null},
          const _HttpResponse({
            'code': 'PGRST116',
            'details': 'The result contains 0 rows',
            'hint': null,
            'message': 'JSON object requested, multiple (or no) rows returned',
          }, statusCode: 406),
          const [],
        ]);
        final client = _client(transport);
        addTearDown(client.dispose);
        final writer = AppleProfileNameWriter(
          store: SupabaseAppleProfileNameStore(client),
        );

        // When
        final result = await _write(writer);

        // Then
        expect(
          result,
          AppleProfileNameWriteOutcome.warningReconcileMissingOrInvisible,
        );
        expect(transport.requests.map((request) => request.method), [
          'GET',
          'PATCH',
          'GET',
        ]);
      },
    );

    test(
      'does not treat a multi-row PGRST116 response as a CAS miss',
      () async {
        // Given
        final transport = _RecordingHttpClient([
          const {'id': 'user-1', 'name': null},
          const _HttpResponse({
            'code': 'PGRST116',
            'details': 'The result contains 10 rows',
            'hint': null,
            'message': 'JSON object requested, multiple (or no) rows returned',
          }, statusCode: 406),
        ]);
        final client = _client(transport);
        addTearDown(client.dispose);
        final writer = AppleProfileNameWriter(
          store: SupabaseAppleProfileNameStore(client),
        );

        // When
        final result = await _write(writer);

        // Then
        expect(result, AppleProfileNameWriteOutcome.warningWriteFailed);
        expect(transport.requests.map((request) => request.method), [
          'GET',
          'PATCH',
        ]);
      },
    );

    test(
      'uses the exact observed whitespace value in its CAS filter',
      () async {
        // Given
        final transport = _RecordingHttpClient([
          const {'id': 'user-1'},
        ]);
        final client = _client(transport);
        addTearDown(client.dispose);
        final store = SupabaseAppleProfileNameStore(client);

        // When
        final filled = await store.compareAndSetName(
          const AppleProfileNameCompareAndSet(
            userId: 'user-1',
            observedName: ' \t ',
            replacement: 'Jisu Kim',
          ),
        );

        // Then
        expect(filled, isTrue);
        expect(
          transport.requests.single.url.queryParameters['name'],
          'eq. \t ',
        );
      },
    );
  });
}

Future<AppleProfileNameWriteOutcome> _write(AppleProfileNameWriter writer) =>
    writer.writeNameIfMissing(
      userId: 'user-1',
      givenName: 'Jisu',
      familyName: 'Kim',
    );

SupabaseClient _client(_RecordingHttpClient transport) => SupabaseClient(
  'http://test.invalid',
  'test-key',
  accessToken: () async => 'test-token',
  httpClient: transport,
);

typedef _ReadAction = Future<AppleProfileNameRecord?> Function();
typedef _CompareAndSetAction =
    Future<bool> Function(AppleProfileNameCompareAndSet command);

class _FakeStore implements AppleProfileNameStore {
  _FakeStore({
    required List<_ReadAction> readActions,
    List<_CompareAndSetAction> compareAndSetActions = const [],
  }) : _readActions = List<_ReadAction>.of(readActions),
       _compareAndSetActions = List<_CompareAndSetAction>.of(
         compareAndSetActions,
       );

  final List<_CompareAndSetAction> _compareAndSetActions;
  final List<_ReadAction> _readActions;
  final commands = <AppleProfileNameCompareAndSet>[];
  final readUserIds = <String>[];

  @override
  Future<bool> compareAndSetName(AppleProfileNameCompareAndSet command) {
    commands.add(command);
    return _compareAndSetActions.removeAt(0)(command);
  }

  @override
  Future<AppleProfileNameRecord?> readProfileName(String userId) {
    readUserIds.add(userId);
    return _readActions.removeAt(0)();
  }
}

class _RecordedRequest {
  const _RecordedRequest(this.method, this.url, this.body);

  final String body;
  final String method;
  final Uri url;
}

class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(this._responses);

  final List<Object> _responses;
  final requests = <_RecordedRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await utf8.decoder.bind(request.finalize()).join();
    requests.add(_RecordedRequest(request.method, request.url, body));
    final response = _responses.removeAt(0);
    final responseBody = response is _HttpResponse ? response.body : response;
    final statusCode = response is _HttpResponse ? response.statusCode : 200;
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(responseBody))),
      statusCode,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  }
}

class _HttpResponse {
  const _HttpResponse(this.body, {required this.statusCode});

  final Object body;
  final int statusCode;
}

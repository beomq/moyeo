import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_cover_cache.dart';

class _Downloads implements TripRepository {
  final requests = <Completer<Uint8List>>[];
  @override
  Future<Uint8List> downloadTripCover(
    String tripId,
    String path,
    String viewerId,
  ) {
    final request = Completer<Uint8List>();
    requests.add(request);
    return request.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const key = (tripId: 't', path: 'trips/t/cover_1.jpg');
  const url =
      'https://fixture.invalid/storage/v1/object/sign/trip-assets/trips/t/cover_1.jpg?token=expired';
  test('legacy cover capabilities become paths, not public URLs or tokens', () {
    expect(
      cacheableTripDescription('{"coverImageUrl":"$url","other":1}'),
      '{"coverImageUrl":"${key.path}","other":1}',
    );
    expect(validTripCover('t', tripObjectPath(url)!), isTrue);
    expect(validTripCover('other', key.path), isFalse);
    expect(validTripCover('t', 'trips/t/covers/../receipts/x'), isFalse);
    expect(
      toPublicStorageUrl('https://example.invalid/image'),
      'https://example.invalid/image',
    );
  });

  testWidgets('mounted covers share bytes, expire and discard prior A on A-B-A', (
    tester,
  ) async {
    final repo = _Downloads();
    final viewer = StateProvider<WorkspaceViewerIdentity?>(
      (_) => const WorkspaceViewerIdentity(userId: 'a', generation: 1),
    );
    final c = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
        tripRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(c.dispose);
    const image = TripCoverImage(
      tripId: 't',
      imageUrl: url,
      width: 60,
      height: 60,
      fit: BoxFit.cover,
      errorWidget: Text('fallback'),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Row(children: [image, image])),
      ),
    );
    expect(repo.requests.length, 1);
    c.read(viewer.notifier).state = const WorkspaceViewerIdentity(
      userId: 'b',
      generation: 2,
    );
    await tester.pump();
    c.read(viewer.notifier).state = const WorkspaceViewerIdentity(
      userId: 'a',
      generation: 3,
    );
    await tester.pump();
    expect(repo.requests.length, 3);
    repo.requests.first.complete(Uint8List(1));
    repo.requests[1].complete(Uint8List(2));
    await tester.pump();
    expect(find.text('fallback'), findsNWidgets(2));
    expect(c.read(tripCoverBytesProvider(key)).isLoading, isTrue);
    final imageBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    repo.requests.last.complete(imageBytes);
    await tester.pump();
    expect(c.read(tripCoverBytesProvider(key)).requireValue, same(imageBytes));
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(2));
    await tester.pump(const Duration(minutes: 5));
    await tester.pump();
    expect(repo.requests.length, 4);
    expect(find.text('fallback'), findsNWidgets(2));
    c.invalidate(tripCoverRevisionProvider('t'));
    expect(c.read(tripCoverBytesProvider(key)).isLoading, isTrue);
    await tester.pump();
    expect(repo.requests.length, 5);
    c.read(viewer.notifier).state = null;
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(repo.requests.length, 5);
    await tester.pumpWidget(const SizedBox());
  });
}

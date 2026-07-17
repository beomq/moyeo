import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/receipt_download_repository.dart';

const _tripId = '00000000-0000-4000-8000-000000000021';
const _receiptId = '00000000-0000-4000-8000-000000000022';
const _objectPath = 'trips/$_tripId/receipts/$_receiptId/receipt.jpg';

class _FakeReceiptByteClient implements ReceiptByteClient {
  _FakeReceiptByteClient({this.record});

  final ReceiptObjectRecord? record;
  final List<int> bytes = const <int>[2, 4, 6];
  final List<String> downloadedPaths = <String>[];

  @override
  Future<Uint8List> downloadObject(String path) async {
    downloadedPaths.add(path);
    return Uint8List.fromList(bytes);
  }

  @override
  Future<ReceiptObjectRecord?> findReceipt({
    required String tripId,
    required String receiptId,
  }) async => record;
}

void main() {
  group('ReceiptDownloadRepository', () {
    test('returns authenticated canonical receipt bytes', () async {
      // Given
      final client = _FakeReceiptByteClient(
        record: const ReceiptObjectRecord(
          id: _receiptId,
          tripId: _tripId,
          imagePath: _objectPath,
        ),
      );
      final repository = ReceiptDownloadRepository(client);

      // When
      final result = await repository.downloadReceiptBytes(
        tripId: _tripId,
        receiptId: _receiptId,
      );

      // Then
      switch (result) {
        case Success<Uint8List, Exception>(:final value):
          expect(value, Uint8List.fromList(const <int>[2, 4, 6]));
        case Failure<Uint8List, Exception>():
          fail('expected authenticated receipt bytes');
      }
      expect(client.downloadedPaths, <String>[_objectPath]);
    });

    test(
      'fails closed without requesting a cross-trip or external object',
      () async {
        // Given
        final client = _FakeReceiptByteClient(
          record: const ReceiptObjectRecord(
            id: _receiptId,
            tripId: '00000000-0000-4000-8000-000000000023',
            imagePath: 'https://example.invalid/receipt.jpg',
          ),
        );
        final repository = ReceiptDownloadRepository(client);

        // When
        final result = await repository.downloadReceiptBytes(
          tripId: _tripId,
          receiptId: _receiptId,
        );

        // Then
        expect(result, isA<Failure<Uint8List, Exception>>());
        expect(client.downloadedPaths, isEmpty);
      },
    );
  });
}

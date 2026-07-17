import 'dart:typed_data';

import 'package:moyeo/core/util/result.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum ReceiptDownloadFailureCode { unavailable }

class ReceiptDownloadException implements Exception {
  const ReceiptDownloadException(this.code);

  final ReceiptDownloadFailureCode code;

  @override
  String toString() => 'Receipt download unavailable';
}

class ReceiptObjectRecord {
  const ReceiptObjectRecord({
    required this.id,
    required this.tripId,
    required this.imagePath,
  });

  final String id;
  final String tripId;
  final String imagePath;

  static ReceiptObjectRecord? fromDatabaseRow(Map<String, dynamic> row) {
    final id = row['id'];
    final tripId = row['trip_id'];
    final imagePath = row['image_url'];
    if (id is! String || tripId is! String || imagePath is! String) {
      return null;
    }
    return ReceiptObjectRecord(id: id, tripId: tripId, imagePath: imagePath);
  }
}

abstract interface class ReceiptByteClient {
  Future<ReceiptObjectRecord?> findReceipt({
    required String tripId,
    required String receiptId,
  });

  Future<Uint8List> downloadObject(String path);
}

class SupabaseReceiptByteClient implements ReceiptByteClient {
  SupabaseReceiptByteClient(this._client);

  final SupabaseClient _client;

  @override
  Future<ReceiptObjectRecord?> findReceipt({
    required String tripId,
    required String receiptId,
  }) async {
    final row =
        await _client
            .from('receipts')
            .select('id,trip_id,image_url')
            .eq('id', receiptId)
            .eq('trip_id', tripId)
            .maybeSingle();
    if (row is! Map<String, dynamic>) {
      return null;
    }
    return ReceiptObjectRecord.fromDatabaseRow(row);
  }

  @override
  Future<Uint8List> downloadObject(String path) =>
      _client.storage.from('trip-assets').download(path);
}

class ReceiptDownloadRepository {
  ReceiptDownloadRepository(this._client);

  final ReceiptByteClient _client;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final RegExp _fileNamePattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$',
  );

  Future<Result<Uint8List, Exception>> downloadReceiptBytes({
    required String tripId,
    required String receiptId,
  }) async {
    if (!_uuidPattern.hasMatch(tripId) || !_uuidPattern.hasMatch(receiptId)) {
      return const Result.failure(
        ReceiptDownloadException(ReceiptDownloadFailureCode.unavailable),
      );
    }
    try {
      final record = await _client.findReceipt(
        tripId: tripId,
        receiptId: receiptId,
      );
      if (record == null || !_isCanonicalRecord(record, tripId, receiptId)) {
        return const Result.failure(
          ReceiptDownloadException(ReceiptDownloadFailureCode.unavailable),
        );
      }
      return Result.success(await _client.downloadObject(record.imagePath));
    } on Exception {
      return const Result.failure(
        ReceiptDownloadException(ReceiptDownloadFailureCode.unavailable),
      );
    }
  }

  bool _isCanonicalRecord(
    ReceiptObjectRecord record,
    String requestedTripId,
    String requestedReceiptId,
  ) {
    if (record.id != requestedReceiptId || record.tripId != requestedTripId) {
      return false;
    }
    final segments = record.imagePath.split('/');
    return segments.length == 5 &&
        segments[0] == 'trips' &&
        segments[1] == requestedTripId &&
        segments[2] == 'receipts' &&
        segments[3] == requestedReceiptId &&
        _fileNamePattern.hasMatch(segments[4]);
  }
}

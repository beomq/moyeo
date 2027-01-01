import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/photo_pipeline.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TripSaveUnconfirmed implements Exception {
  const TripSaveUnconfirmed();

  @override
  String toString() => '여행 정보 저장 결과를 확인할 수 없어요. 새로고침해 주세요.';
}

/// How a trip edit treats the cover image.
sealed class TripCoverEdit {
  const TripCoverEdit();
}

final class KeepTripCover extends TripCoverEdit {
  const KeepTripCover();
}

final class RemoveTripCover extends TripCoverEdit {
  const RemoveTripCover();
}

final class ReplaceTripCover extends TripCoverEdit {
  const ReplaceTripCover(this.file);

  final File file;
}

/// One allowed change set for `patch_trip_metadata`. Keys that are absent are
/// left untouched by the server, so concurrent edits of other keys survive.
sealed class TripMetadataPatch {
  const TripMetadataPatch();
}

final class TripDetailsPatch extends TripMetadataPatch {
  const TripDetailsPatch({
    required this.title,
    required this.startDate,
    required this.endDate,
    required this.cover,
  });

  final String title;
  final String startDate;
  final String endDate;
  final TripCoverEdit cover;
}

final class TripTreasurerPatch extends TripMetadataPatch {
  const TripTreasurerPatch(this.treasurerId);

  final String treasurerId;
}

class TripMetadataRepository {
  TripMetadataRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<Result<void, Exception>> patchTripMetadata({
    required String tripId,
    required TripMetadataPatch patch,
  }) async {
    try {
      final body = switch (patch) {
        TripTreasurerPatch(:final treasurerId) => {'treasurer_id': treasurerId},
        TripDetailsPatch() => {
          'title': patch.title,
          'start_date': patch.startDate,
          'end_date': patch.endDate,
          ...switch (patch.cover) {
            KeepTripCover() => const <String, Object?>{},
            RemoveTripCover() => const {'cover_image_path': null},
            ReplaceTripCover(:final file) => {
              'cover_image_path': await _uploadCover(tripId, file),
            },
          },
        },
      };
      final response = await _client.rpc(
        'patch_trip_metadata',
        params: {'p_trip_id': tripId, 'p_patch': body},
      );
      if (response is! Map ||
          response['id'] != tripId ||
          response['affected_rows'] is! int ||
          response['affected_rows'] != 1) {
        return Result.failure(Exception('여행 정보 저장 결과를 확인할 수 없어요.'));
      }
      return const Result.success(null);
    } on PostgrestException catch (error) {
      return Result.failure(Exception(_messageFor(error.message)));
    } on StorageException catch (error) {
      return Result.failure(Exception('커버 이미지 업로드 실패: ${error.message}'));
    } on PlaceRemovalException catch (error) {
      return Result.failure(Exception(error.toString()));
    } on Exception {
      return const Result.failure(TripSaveUnconfirmed());
    }
  }

  Future<String> _uploadCover(String tripId, File file) async {
    final storagePath =
        'trips/$tripId/cover_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await PhotoPipeline.uploadWithoutPlace(
      file,
      (clean) => _client.storage.from('trip-assets').upload(storagePath, clean),
    );
    return storagePath;
  }

  static String _messageFor(String code) {
    if (code.contains('trip_metadata_forbidden')) {
      return '여행장만 여행 정보와 총무를 바꿀 수 있어요.';
    }
    if (code.contains('trip_treasurer_not_accepted')) {
      return '현재 참여 중인 멤버만 총무로 지정할 수 있어요.';
    }
    if (code.contains('trip_metadata_invalid_range')) {
      return '종료일은 시작일보다 빠를 수 없어요.';
    }
    if (code.contains('trip_description_not_mergeable')) {
      return '기존 여행 설명 형식 때문에 이 항목을 바꿀 수 없어요.';
    }
    if (code.contains('not_authenticated')) {
      return '로그인 세션이 만료됐어요.';
    }
    return '여행 정보를 저장하지 못했어요.';
  }
}

final tripMetadataRepositoryProvider = Provider<TripMetadataRepository>(
  (ref) => TripMetadataRepository(),
);

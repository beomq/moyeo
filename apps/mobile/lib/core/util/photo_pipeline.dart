import 'dart:io';
import 'package:exif/exif.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class PhotoExif {
  final DateTime? takenAt;
  final double? latitude;
  final double? longitude;

  const PhotoExif({this.takenAt, this.latitude, this.longitude});
}

class PhotoVariantFiles {
  final File original;
  final File compressed;
  final File thumbnail;

  const PhotoVariantFiles({
    required this.original,
    required this.compressed,
    required this.thumbnail,
  });
}

class PhotoUploadPlan {
  final String photoId;
  final String originalPath;
  final String compressedPath;
  final String thumbnailPath;

  const PhotoUploadPlan({
    required this.photoId,
    required this.originalPath,
    required this.compressedPath,
    required this.thumbnailPath,
  });
}

class PhotoPipeline {
  static const _uuid = Uuid();

  // 1. EXIF 데이터 읽기
  static Future<PhotoExif> readExif(File file) async {
    try {
      final bytes = await file.readAsBytes();
      final tags = await readExifFromBytes(bytes);

      if (tags.isEmpty) {
        return const PhotoExif();
      }

      // 1) 촬영 일자 파싱
      DateTime? takenAt;
      final dateTag =
          tags['Image DateTimeOriginal'] ??
          tags['EXIF DateTimeOriginal'] ??
          tags['Image DateTime'];
      if (dateTag != null) {
        takenAt = _parseExifDate(dateTag.toString());
      }

      // 2) GPS 위도/경도 파싱
      double? latitude;
      double? longitude;
      final latTag = tags['GPS GPSLatitude'];
      final latRefTag = tags['GPS GPSLatitudeRef'];
      final lngTag = tags['GPS GPSLongitude'];
      final lngRefTag = tags['GPS GPSLongitudeRef'];

      if (latTag != null && latRefTag != null) {
        final latValues = latTag.values.toList();
        latitude = _convertGps(latValues, latRefTag.toString());
      }
      if (lngTag != null && lngRefTag != null) {
        final lngValues = lngTag.values.toList();
        longitude = _convertGps(lngValues, lngRefTag.toString());
      }

      return PhotoExif(
        takenAt: takenAt,
        latitude: latitude,
        longitude: longitude,
      );
    } catch (_) {
      return const PhotoExif();
    }
  }

  // 2. 사진 압축 및 리사이즈 처리 (원본, 압축본, 썸네일 파일 생성)
  static Future<PhotoVariantFiles> generateVariants(File originalFile) async {
    final tempDir = await getTemporaryDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    final compressedPath = '${tempDir.path}/${timestamp}_compressed.webp';
    final thumbnailPath = '${tempDir.path}/${timestamp}_thumb.webp';

    // compressed: long edge 1920, quality 82, format WebP
    final compressedResult = await FlutterImageCompress.compressAndGetFile(
      originalFile.path,
      compressedPath,
      minWidth: 1920,
      minHeight: 1920,
      quality: 82,
      format: CompressFormat.webp,
    );

    if (compressedResult == null) {
      throw Exception('Compressed variant generation failed.');
    }

    // thumbnail: long edge 400, quality 78, format WebP
    final thumbnailResult = await FlutterImageCompress.compressAndGetFile(
      originalFile.path,
      thumbnailPath,
      minWidth: 400,
      minHeight: 400,
      quality: 78,
      format: CompressFormat.webp,
    );

    if (thumbnailResult == null) {
      throw Exception('Thumbnail variant generation failed.');
    }

    return PhotoVariantFiles(
      original: originalFile,
      compressed: File(compressedResult.path),
      thumbnail: File(thumbnailResult.path),
    );
  }

  // 3. 업로드 경로 플랜 생성
  static PhotoUploadPlan buildUploadPlan({
    required String tripId,
    required String originalFileName,
  }) {
    final photoId = _uuid.v4();
    final ext = originalFileName.split('.').last.toLowerCase();

    // HEIC는 flutter_image_compress 등을 거쳐도 원본 저장은 HEIC 확장자로 진행하므로 확장자 보존
    final basePath = 'trips/$tripId/photos/$photoId';

    return PhotoUploadPlan(
      photoId: photoId,
      originalPath: '$basePath/original.$ext',
      compressedPath: '$basePath/compressed.webp',
      thumbnailPath: '$basePath/thumb.webp',
    );
  }

  // EXIF 날짜 파싱 헬퍼
  static DateTime? _parseExifDate(String value) {
    try {
      // EXIF 날짜는 보통 "YYYY:MM:DD HH:MM:SS"
      final parts = value.split(' ');
      if (parts.length == 2) {
        final datePart = parts[0].replaceAll(':', '-');
        final timePart = parts[1];
        return DateTime.tryParse('$datePart $timePart');
      }
      return DateTime.tryParse(value);
    } catch (_) {
      return null;
    }
  }

  // GPS Rational -> Decimal 변환 헬퍼
  static double? _convertGps(List<dynamic> values, String ref) {
    if (values.length < 3) return null;
    try {
      final double degrees = _ratioToDouble(values[0]);
      final double minutes = _ratioToDouble(values[1]);
      final double seconds = _ratioToDouble(values[2]);

      double val = degrees + (minutes / 60.0) + (seconds / 3600.0);
      if (ref == 'S' || ref == 'W') {
        val = -val;
      }
      return val;
    } catch (_) {
      return null;
    }
  }

  static double _ratioToDouble(dynamic value) {
    if (value is num) return value.toDouble();
    final str = value.toString();
    if (str.contains('/')) {
      final parts = str.split('/');
      if (parts.length == 2) {
        final num = double.tryParse(parts[0]);
        final den = double.tryParse(parts[1]);
        if (num != null && den != null && den != 0) {
          return num / den;
        }
      }
    }
    return double.tryParse(str) ?? 0.0;
  }
}

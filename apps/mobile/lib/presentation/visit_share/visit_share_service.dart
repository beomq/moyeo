import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

final visitShareServiceProvider = Provider<VisitShareService>(
  (ref) => const SharePlusVisitShareService(),
);

final visitShareImageRendererProvider = Provider<VisitShareImageRenderer>(
  (ref) => const VisitShareImageRenderer(),
);

class VisitShareImageRenderer {
  const VisitShareImageRenderer();

  Future<Uint8List> renderPng(
    RenderRepaintBoundary boundary, {
    double pixelRatio = 3,
  }) async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final data = await image.toByteData(format: ImageByteFormat.png);
      if (data == null) throw StateError('PNG encoder returned no bytes');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}

enum VisitNativeShareResult { success, dismissed, unavailable }

abstract interface class VisitShareService {
  Future<VisitNativeShareResult> sharePng({
    required Uint8List pngBytes,
    required Rect sharePositionOrigin,
  });
}

final class SharePlusVisitShareService implements VisitShareService {
  const SharePlusVisitShareService();

  @override
  Future<VisitNativeShareResult> sharePng({
    required Uint8List pngBytes,
    required Rect sharePositionOrigin,
  }) async {
    final result = await Share.shareXFiles(
      [XFile.fromData(pngBytes, mimeType: 'image/png')],
      subject: '나의 여행 지도',
      sharePositionOrigin: sharePositionOrigin,
      fileNameOverrides: const ['moyeo-visit-map.png'],
    );
    return switch (result.status) {
      ShareResultStatus.success => VisitNativeShareResult.success,
      ShareResultStatus.dismissed => VisitNativeShareResult.dismissed,
      ShareResultStatus.unavailable => VisitNativeShareResult.unavailable,
    };
  }
}

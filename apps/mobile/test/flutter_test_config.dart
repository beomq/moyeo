import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final comparator = goldenFileComparator;
  if (comparator is LocalFileComparator) {
    goldenFileComparator = _TextEdgeTolerantComparator(comparator.basedir);
  }
  await testMain();
}

/// Accepts golden differences limited to glyph edges, which vary between macOS
/// versions even with bundled fonts.
///
/// Both limits must hold, so a recolored area or a moved element still fails.
final class _TextEdgeTolerantComparator extends LocalFileComparator {
  _TextEdgeTolerantComparator(Uri basedir)
    : super(basedir.resolve('flutter_test_config.dart'));

  static const _maxDifferentPixels = 0.005;
  static const _maxChannelDelta = 64;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final goldenBytes = Uint8List.fromList(await getGoldenBytes(golden));
    if (await _differsOnlyAtTextEdges(imageBytes, goldenBytes)) return true;
    return super.compare(imageBytes, golden);
  }

  Future<bool> _differsOnlyAtTextEdges(
    Uint8List actual,
    Uint8List golden,
  ) async {
    final (actualImage, goldenImage) = (
      await _decode(actual),
      await _decode(golden),
    );
    try {
      if (actualImage.width != goldenImage.width ||
          actualImage.height != goldenImage.height) {
        return false;
      }
      final actualPixels = await _pixels(actualImage);
      final goldenPixels = await _pixels(goldenImage);
      var differentPixels = 0;
      for (var pixel = 0; pixel < actualPixels.length; pixel += 4) {
        var delta = 0;
        for (var channel = pixel; channel < pixel + 4; channel++) {
          final channelDelta =
              (actualPixels[channel] - goldenPixels[channel]).abs();
          if (channelDelta > delta) delta = channelDelta;
        }
        if (delta > _maxChannelDelta) return false;
        if (delta > 0) differentPixels++;
      }
      return differentPixels <= actualPixels.length / 4 * _maxDifferentPixels;
    } finally {
      actualImage.dispose();
      goldenImage.dispose();
    }
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<Uint8List> _pixels(ui.Image image) async =>
      (await image.toByteData())!.buffer.asUint8List();
}

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

int imagePixels(double extent, double dpr) => (extent * dpr).ceil();

/// Decode for the actual crop, not a bounding box that fits *inside* it.
class CoverFileImage extends FileImage {
  CoverFileImage(super.file, Size box, double dpr)
    : _width = imagePixels(box.width, dpr),
      _height = imagePixels(box.height, dpr);

  final int _width;
  final int _height;

  ui.TargetImageSize _target(int width, int height) {
    if (_width >= width || _height >= height) {
      return const ui.TargetImageSize();
    }
    // The codec supplies the oriented dimensions. Round the two equal
    // margins together: a half-pixel centre crop blurs fine lines.
    final scale = math.max(_width / width, _height / height);
    int centred(int source, int extent) {
      final inset = ((source * scale - extent) / 2).round();
      return math.min(source, extent + 2 * inset);
    }

    return ui.TargetImageSize(
      width: centred(width, _width),
      height: centred(height, _height),
    );
  }

  @override
  ImageStreamCompleter loadImage(FileImage key, ImageDecoderCallback decode) {
    return super.loadImage(key, (buffer, {getTargetSize}) {
      return decode(buffer, getTargetSize: _target);
    });
  }

  // A new selection can reuse a path. Rebuilds retain the same File instance.
  @override
  bool operator ==(Object other) =>
      other is CoverFileImage &&
      identical(file, other.file) &&
      _width == other._width &&
      _height == other._height;

  @override
  int get hashCode => Object.hash(identityHashCode(file), _width, _height);
}

class PickedPhoto extends StatelessWidget {
  const PickedPhoto(this.file, {super.key, this.errorBuilder});

  final File file;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder:
          (context, constraints) => Image(
            // Keep the last frame across resizes, never across selections.
            key: ObjectKey(file),
            gaplessPlayback: true,
            image: CoverFileImage(file, constraints.biggest, dpr),
            fit: BoxFit.cover,
            errorBuilder: errorBuilder,
          ),
    );
  }
}

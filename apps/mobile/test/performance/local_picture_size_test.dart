import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'preview_fixture.dart';

void main() {
  late File file;
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('preview-');
    addTearDown(() => dir.deleteSync(recursive: true));
    file = File('${dir.path}/preview.jpg');
  });

  for (final preview in Preview.values) {
    for (final (width, height, rotate) in [
      (4032, 3024, false),
      (3024, 4032, false),
      (3024, 3024, false),
      (96, 64, false),
      (4032, 3024, true),
    ]) {
      testWidgets(
        '$preview covers without full decode: $width×$height rotate=$rotate',
        (tester) async {
          final bytes = stripedJpeg(width, height, rotate: rotate);
          file.writeAsBytesSync(bytes);
          await openPreview(tester, preview, file);
          final decoded = await decodedSize(tester, preview);
          final box =
              tester.getSize(
                find.byType(preview == Preview.avatar ? CircleAvatar : Image),
              ) *
              tester.view.devicePixelRatio;
          final source =
              rotate
                  ? Size(height.toDouble(), width.toDouble())
                  : Size(width.toDouble(), height.toDouble());
          final target = applyBoxFit(BoxFit.cover, source, box);
          final scale = (box.width / target.source.width).clamp(0.0, 1.0);
          final expected = source * scale;
          expect(decoded.width, closeTo(expected.width, 2));
          expect(decoded.height, closeTo(expected.height, 2));
          expect(
            decoded.width,
            inInclusiveRange(
              box.width.ceil().clamp(0, source.width),
              source.width,
            ),
          );
          expect(
            decoded.height,
            inInclusiveRange(
              box.height.ceil().clamp(0, source.height),
              source.height,
            ),
          );
          expect(file.readAsBytesSync(), bytes);
        },
      );
    }
  }

  const folded = Size(466, 678);
  const open = Size(951, 669);
  testWidgets('centred grid crop starts on a physical pixel', (tester) async {
    file.writeAsBytesSync(stripedJpeg(4032, 3024, rotate: true));
    await openPreview(tester, Preview.grid, file, size: folded);
    final decoded = await decodedSize(tester, Preview.grid);
    final box =
        tester.getSize(find.byType(Image)) * tester.view.devicePixelRatio;
    final crop = applyBoxFit(BoxFit.cover, decoded, box).source;
    final top = (decoded.height - crop.height) / 2;
    expect(top, closeTo(top.round(), 0.001));
  });

  for (final (from, to) in [(folded, open), (open, folded)]) {
    testWidgets('keeps the preview while resizing from $from to $to', (
      tester,
    ) async {
      file.writeAsBytesSync(stripedJpeg(4032, 3024));
      await openPreview(tester, Preview.shopping, file, size: from);
      final initial = await decodedSize(tester, Preview.shopping);
      final raw = find.byType(RawImage);
      await tester.pump();
      expect(tester.widget<RawImage>(raw).image?.width, initial.width);

      tester.view.physicalSize = to * tester.view.devicePixelRatio;
      await tester.pump();
      expect(tester.widget<RawImage>(raw).image, isNotNull);
      final width = tester.getSize(raw).width * tester.view.devicePixelRatio;
      expect(width, isNot(initial.width));
      final resized = await decodedSize(tester, Preview.shopping);
      await tester.pump();
      expect(resized.width, width.ceil());
      expect(tester.widget<RawImage>(raw).image?.width, resized.width);
    });
  }

  testWidgets('a second selection at the same path shows the new picture', (
    tester,
  ) async {
    file.writeAsBytesSync(stripedJpeg(96, 64));
    await openPreview(tester, Preview.shopping, file);
    expect(await decodedSize(tester, Preview.shopping), const Size(96, 64));
    await tester.pump();
    final raw = find.byType(RawImage);
    expect(tester.widget<RawImage>(raw).image?.width, 96);
    file.writeAsBytesSync(stripedJpeg(64, 96));
    await tester.tap(find.text('갤러리'));
    await tester.pump();
    expect(tester.widget<RawImage>(raw).image?.width, isNot(96));
    expect(await decodedSize(tester, Preview.shopping), const Size(64, 96));
    await tester.pump();
    expect(tester.widget<RawImage>(raw).image?.width, 64);
  });
}

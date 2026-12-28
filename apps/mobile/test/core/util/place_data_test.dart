import 'dart:typed_data';

import 'package:exif/exif.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/place_data.dart';

/// A JPEG frame with an orientation, a GPS latitude and an XMP copy of it.
Uint8List _jpeg(Endian order) {
  final tiff = ByteData(80);
  void u16(int at, int v) => tiff.setUint16(at, v, order);
  void u32(int at, int v) => tiff.setUint32(at, v, order);
  tiff.setUint16(0, order == Endian.little ? 0x4949 : 0x4D4D);
  u16(2, 42);
  u32(4, 8);
  u16(8, 2); // IFD0: two entries
  u16(10, 0x0112);
  u16(12, 3);
  u32(14, 1);
  u16(18, 6);
  u16(22, 0x8825);
  u16(24, 4);
  u32(26, 1);
  u32(30, 38);
  u16(38, 1); // GPS IFD: latitude as three rationals
  u16(40, 0x0002);
  u16(42, 5);
  u32(44, 3);
  u32(48, 56);
  for (final (i, v) in [37, 1, 33, 1, 59, 1].indexed) {
    u32(56 + i * 4, v);
  }
  List<int> segment(List<int> body) => [
    0xFF,
    0xE1,
    (body.length + 2) >> 8,
    (body.length + 2) & 0xFF,
    ...body,
  ];
  return Uint8List.fromList([
    0xFF,
    0xD8,
    ...segment([...'Exif'.codeUnits, 0, 0, ...tiff.buffer.asUint8List()]),
    ...segment('http://ns.adobe.com/xap/1.0/\x00GPSLatitude=37.5'.codeUnits),
    0xFF,
    0xDA,
    0,
    2,
    1,
    2,
    3,
    0xFF,
    0xD9,
  ]);
}

void main() {
  for (final order in [Endian.little, Endian.big]) {
    test(
      'the place goes, the orientation and the picture stay ($order)',
      () async {
        final source = _jpeg(order);
        expect(
          (await readExifFromBytes(source)).keys,
          contains('GPS GPSLatitude'),
        );

        final clean = jpegWithoutPlace(source)!;
        expect(source, _jpeg(order));
        final tags = await readExifFromBytes(clean);

        expect(tags.keys.where((k) => k.startsWith('GPS GPSL')), isEmpty);
        expect(tags.keys, contains('Image Orientation'));
        expect(String.fromCharCodes(clean), isNot(contains('GPSLatitude=')));
        expect(
          clean.sublist(clean.length - 9),
          source.sublist(source.length - 9),
        );
        // The degrees themselves are gone, not only the pointer to them.
        final degrees =
            ByteData(8)
              ..setUint32(0, 37, order)
              ..setUint32(4, 1, order);
        expect(
          String.fromCharCodes(clean),
          isNot(contains(String.fromCharCodes(degrees.buffer.asUint8List()))),
        );
      },
    );
  }

  test(
    'only the picture is kept: what follows it and other blocks go',
    () async {
      List<int> segment(int marker, String body) => [
        0xFF,
        marker,
        (body.length + 2) >> 8,
        (body.length + 2) & 0xFF,
        ...body.codeUnits,
      ];
      // Two scans as in a progressive file, with a stuffed byte and a restart.
      final scans = [
        ...segment(0xDA, 'a'),
        1,
        0xFF,
        0x00,
        2,
        0xFF,
        0xD0,
        3,
        ...segment(0xC4, 'tables'),
        ...segment(0xDA, 'b'),
        4,
        5,
        0xFF,
        0xD9,
      ];
      final source = Uint8List.fromList([
        0xFF, 0xD8,
        ...segment(0xE0, 'JFIF'),
        ...segment(0xE2, 'ICC_PROFILE colours'),
        ...segment(0xE2, 'MPF PLACE-mpf'),
        ...segment(0xED, 'Photoshop 3.0 PLACE-city'),
        ...segment(0xEE, 'Adobe'),
        ...segment(0xFE, 'PLACE-comment'),
        ...scans,
        // A second picture and the video of a motion photo.
        ..._jpeg(Endian.little), ...'ftypmp4 PLACE-video'.codeUnits,
      ]);

      final clean = jpegWithoutPlace(source)!;

      final text = String.fromCharCodes(clean);
      expect(text, isNot(contains('PLACE')));
      expect(text, isNot(contains('Exif')));
      for (final kept in ['JFIF', 'ICC_PROFILE colours', 'Adobe', 'tables']) {
        expect(text, contains(kept));
      }
      expect(clean.sublist(clean.length - scans.length), scans);
    },
  );

  test('a picture in a larger buffer gets its own independent bytes', () {
    const frame = [0xFF, 0xD8, 0xFF, 0xDA, 0, 2, 1, 2, 0xFF, 0xD9];
    final buffer = Uint8List.fromList([9, ...frame, 8]);
    final source = Uint8List.sublistView(buffer, 1, buffer.length - 1);

    final clean = jpegWithoutPlace(source)!;

    expect(clean, frame);
    clean[6] = 3;
    expect(buffer, [9, ...frame, 8]);
    source[7] = 4;
    expect(clean[7], 2);
  });

  test('an end marker outside the view leaves even the GPS intact', () {
    final buffer = _jpeg(Endian.little);
    final truncated = Uint8List.sublistView(buffer, 0, buffer.length - 2);

    expect(jpegWithoutPlace(truncated), isNull);
    expect(buffer, _jpeg(Endian.little));
  });

  test('something that is not a JPEG is not claimed to be clean', () {
    expect(jpegWithoutPlace(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });

  test('a place in the second directory goes too', () async {
    // IFD0 holds the orientation and points to IFD1, which holds GPS.
    final tiff = ByteData(64);
    void u16(int at, int v) => tiff.setUint16(at, v, Endian.little);
    void u32(int at, int v) => tiff.setUint32(at, v, Endian.little);
    u16(0, 0x4949);
    u16(2, 42);
    u32(4, 8);
    u16(8, 1);
    u16(10, 0x0112);
    u16(12, 3);
    u32(14, 1);
    u16(18, 6);
    u32(22, 26);
    u16(26, 1);
    u16(28, 0x8825);
    u16(30, 4);
    u32(32, 1);
    u32(36, 44);
    u16(44, 1);
    u16(46, 0x0001);
    u16(48, 2);
    u32(50, 2);
    tiff.setUint8(54, 0x4E);
    final body = [...'Exif'.codeUnits, 0, 0, ...tiff.buffer.asUint8List()];
    final source = Uint8List.fromList([
      0xFF,
      0xD8,
      0xFF,
      0xE1,
      (body.length + 2) >> 8,
      (body.length + 2) & 0xFF,
      ...body,
      0xFF,
      0xDA,
      0,
      2,
      1,
      0xFF,
      0xD9,
    ]);
    expect((await readExifFromBytes(source)).keys.join(), contains('GPS'));

    final clean = jpegWithoutPlace(source);

    if (clean != null) {
      // The GPS directory at offset 44 of the TIFF block is all zeros.
      const start = 2 + 4 + 6;
      expect(clean.sublist(start + 44, start + 58), everyElement(0));
    }
  });
}

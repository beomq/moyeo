import 'dart:typed_data';

/// Takes where a picture was taken out of a JPEG without encoding it again, so
/// the pixels and the orientation stay. Only what draws the first picture is
/// kept: what follows its end (a second picture, the video of a motion photo)
/// and every other application block or comment is left out. Returns null for
/// anything that is not a whole JPEG.
Uint8List? jpegWithoutPlace(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
  // The builder copies each range on add. Only EXIF needs editing first.
  Uint8List range(int start, int end) =>
      Uint8List.sublistView(bytes, start, end).asUnmodifiableView();

  final out = BytesBuilder()..add([0xFF, 0xD8]);
  var at = 2;
  while (at + 2 <= bytes.length && bytes[at] == 0xFF) {
    final marker = bytes[at + 1];
    if (marker == 0xFF) {
      at++;
      continue;
    }
    if (marker == 0xD9) return (out..add([0xFF, 0xD9])).takeBytes();
    if (at + 4 > bytes.length) return null;
    final length = (bytes[at + 2] << 8) + bytes[at + 3];
    final end = at + 2 + length;
    if (length < 2 || end > bytes.length) return null;
    final segment = range(at, end);
    at = end;
    switch (marker) {
      case 0xE1:
        // The other APP1 is XMP, which repeats the place.
        if (_startsWith(segment, 4, 'Exif')) {
          final exif = Uint8List.fromList(segment);
          if (!_clearGps(exif, 10)) return null;
          out.add(exif);
        }
      case 0xE2:
        if (_startsWith(segment, 4, 'ICC_PROFILE')) out.add(segment);
      case 0xE0 || 0xEE:
        out.add(segment);
      // Every other application block, extension and comment.
      case >= 0xE3 && <= 0xED || >= 0xEF && <= 0xFE:
        break;
      default:
        out.add(segment);
    }
    if (marker == 0xDA) {
      // Compressed data runs to the next marker; FF00 and restarts are data.
      var next = at;
      while (next + 1 < bytes.length &&
          !(bytes[next] == 0xFF && _endsScan(bytes[next + 1]))) {
        next++;
      }
      if (next + 1 >= bytes.length) return null;
      out.add(range(at, next));
      at = next;
    }
  }
  return null;
}

bool _endsScan(int after) =>
    after != 0x00 && after != 0xFF && (after < 0xD0 || after > 0xD7);

bool _startsWith(Uint8List data, int at, String text) =>
    data.length >= at + text.length &&
    String.fromCharCodes(data, at, at + text.length) == text;

/// Zeroes the GPS directory of the TIFF block at [start] and the values it
/// points to, and leaves it with no entries.
bool _clearGps(Uint8List data, int start) {
  if (data.length < start + 8) return false;
  final view = ByteData.sublistView(data, start);
  final order = view.getUint16(0) == 0x4949 ? Endian.little : Endian.big;
  bool fits(int offset, int length) =>
      offset >= 0 && offset + length <= view.lengthInBytes;
  // Every directory of the chain: IFD1, the thumbnail's, can name a place too.
  final seen = <int>{};
  var directory = view.getUint32(4, order);
  while (directory != 0) {
    if (!seen.add(directory) || !fits(directory, 2)) return false;
    final count = view.getUint16(directory, order);
    if (!fits(directory + 2 + count * 12, 4)) return false;
    if (!_clearEntries(data, view, start, order, directory, count)) {
      return false;
    }
    directory = view.getUint32(directory + 2 + count * 12, order);
  }
  return true;
}

bool _clearEntries(
  Uint8List data,
  ByteData view,
  int start,
  Endian order,
  int directory,
  int count,
) {
  bool fits(int offset, int length) =>
      offset >= 0 && offset + length <= view.lengthInBytes;
  for (var i = 0; i < count; i++) {
    final entry = directory + 2 + i * 12;
    if (!fits(entry, 12)) return false;
    if (view.getUint16(entry, order) != 0x8825) continue;
    final gps = view.getUint32(entry + 8, order);
    if (!fits(gps, 2)) return false;
    final tags = view.getUint16(gps, order);
    if (!fits(gps + 2, tags * 12)) return false;
    for (var j = 0; j < tags; j++) {
      final tag = gps + 2 + j * 12;
      const sizes = [0, 1, 1, 2, 4, 8, 1, 1, 2, 4, 8, 4, 8];
      final type = view.getUint16(tag + 2, order);
      final length =
          (type < sizes.length ? sizes[type] : 0) *
          view.getUint32(tag + 4, order);
      if (length > 4) {
        final value = view.getUint32(tag + 8, order);
        if (!fits(value, length)) return false;
        data.fillRange(start + value, start + value + length, 0);
      }
    }
    data.fillRange(start + gps, start + gps + 2 + tags * 12, 0);
  }
  return true;
}

import 'package:supabase_flutter/supabase_flutter.dart';

/// [query] must end its ORDER BY with [key], unique in the selected scope.
/// Never return the prefix if a page fails or the offset boundary moved.
Future<List<Map<String, dynamic>>> orderedPages(
  PostgrestTransformBuilder<dynamic> Function() query, {
  String key = 'id',
  String? versionKey,
  String? tripId,
  bool Function()? current,
}) async {
  const size = 250;
  final rows = <Map<String, dynamic>>[];
  final ids = <String>{};
  var restarted = false;
  while (true) {
    // Re-read the boundary so a removal/insertion before this offset cannot
    // silently shift a row out of view. One request still suffices below cap.
    final offset = rows.isEmpty ? 0 : rows.length - 1;
    final page = await query().range(offset, offset + size - 1) as List;
    if (current?.call() == false) throw Exception('로그인 사용자가 변경되었습니다.');
    if (page.length > size) throw const FormatException('Invalid page size');
    if (offset != 0 && (page.isEmpty || page.first[key] != rows.last[key])) {
      throw const FormatException('목록이 변경되었습니다. 다시 조회해 주세요.');
    }
    if (offset != 0 && versionKey != null &&
        page.first[versionKey] != rows.last[versionKey]) {
      if (restarted) throw const FormatException('목록이 변경되었습니다. 다시 조회해 주세요.');
      restarted = true;
      rows.clear();
      ids.clear();
      continue;
    }
    for (final row in page.skip(offset == 0 ? 0 : 1).cast<Map<String, dynamic>>()) {
      final id = row[key];
      if (id is! String || id.isEmpty || !ids.add(id) ||
          (tripId != null && row['trip_id'] != tripId)) {
        throw const FormatException('Invalid or repeated row');
      }
      rows.add(row);
    }
    if (page.length < size) return rows;
  }
}

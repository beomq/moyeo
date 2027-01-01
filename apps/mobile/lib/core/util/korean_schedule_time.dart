/// The offset every schedule without a zone of its own is stored with. It says
/// how to get back the clock that was typed, not where that clock hangs: see
/// PlaceClock.
const legacyScheduleZone = 'Asia/Seoul';

final _withOffset = RegExp(r'[T ]\d{2}:\d{2}.*(?:[zZ]|[+-]\d{2}(?::?\d{2})?)$');
final _utcEnd = RegExp(r'(?:\.0+)?Z$');

/// The same instant written as Korean time (`2026-07-10T10:00:00+09:00`).
///
/// The server may answer in any offset, so its date and time must never be cut
/// out of the text as they are. One without an offset is a wall time already.
String? inKoreanTime(String? instant) {
  if (instant == null || !_withOffset.hasMatch(instant)) return instant;
  final parsed = DateTime.tryParse(instant);
  if (parsed == null) return instant;
  final korean = parsed.toUtc().add(const Duration(hours: 9));
  return korean.toIso8601String().replaceFirst(_utcEnd, '+09:00');
}

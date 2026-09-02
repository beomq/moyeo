import 'dart:convert';

const maxLegacyJwtJsonDepth = 32;
const maxLegacyJwtEncodedSegmentLength = 8192;
const maxLegacyJwtPayloadBytes = 4096;
const _maxLegacyJwtValueLength = maxLegacyJwtEncodedSegmentLength * 3 + 2;

/// Returns whether a legacy JWT-shaped Supabase key is explicitly client-safe.
///
/// Claims are parsed without signature verification. Only a decoded object
/// whose exact `role` claim is `anon` is accepted. Duplicate object names at
/// every nesting level are rejected after JSON escape decoding.
bool isClientSafeLegacyPublishableKey(String value) {
  if (value.length > _maxLegacyJwtValueLength) return false;

  final segments = value.split('.');
  if (segments.length != 3 || segments.any((segment) => segment.isEmpty)) {
    return false;
  }

  try {
    _decodeJsonObject(segments[0]);
    final payload = _decodeJsonObject(segments[1], isPayload: true);
    _validateBase64UrlSegment(segments[2]);
    return payload['role'] == 'anon';
  } on FormatException {
    return false;
  }
}

Map<String, Object?> _decodeJsonObject(
  String segment, {
  bool isPayload = false,
}) {
  final bytes = _decodeBase64UrlSegment(segment);
  if (isPayload && bytes.length > maxLegacyJwtPayloadBytes) {
    throw const FormatException('JWT payload is too large');
  }
  final source = utf8.decode(bytes, allowMalformed: false);
  final decoded = _StrictJsonParser(source).parse();
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('JWT segment must be an object');
  }
  return decoded;
}

List<int> _decodeBase64UrlSegment(String segment) {
  return base64Url.decode(_normalizeBase64UrlSegment(segment));
}

void _validateBase64UrlSegment(String segment) {
  _normalizeBase64UrlSegment(segment);
}

String _normalizeBase64UrlSegment(String segment) {
  if (segment.length > maxLegacyJwtEncodedSegmentLength) {
    throw const FormatException('Base64URL segment is too large');
  }
  if (!RegExp(r'^[A-Za-z0-9_-]+={0,2}$').hasMatch(segment)) {
    throw const FormatException('Invalid Base64URL segment');
  }

  final firstPadding = segment.indexOf('=');
  final unpadded =
      firstPadding == -1 ? segment : segment.substring(0, firstPadding);
  final paddingLength = segment.length - unpadded.length;
  final remainder = unpadded.length % 4;
  if (remainder == 1) throw const FormatException('Invalid Base64URL length');

  final requiredPadding = (4 - remainder) % 4;
  if (paddingLength != 0 && paddingLength != requiredPadding) {
    throw const FormatException('Invalid Base64URL padding');
  }

  return '$unpadded${List.filled(requiredPadding, '=').join()}';
}

final class _StrictJsonParser {
  _StrictJsonParser(this.source);

  final String source;
  var _index = 0;

  Object? parse() {
    final value = _parseValue(1);
    _skipWhitespace();
    if (_index != source.length) _fail();
    return value;
  }

  Object? _parseValue(int depth) {
    _skipWhitespace();
    if (_index >= source.length) _fail();

    final code = source.codeUnitAt(_index);
    if (depth > maxLegacyJwtJsonDepth && (code == 0x5b || code == 0x7b)) {
      _fail();
    }

    return switch (code) {
      0x22 => _parseString(),
      0x5b => _parseArray(depth),
      0x7b => _parseObject(depth),
      0x66 => _parseLiteral('false', false),
      0x6e => _parseLiteral('null', null),
      0x74 => _parseLiteral('true', true),
      0x2d || >= 0x30 && <= 0x39 => _parseNumber(),
      _ => _fail(),
    };
  }

  Map<String, Object?> _parseObject(int depth) {
    _index++;
    _skipWhitespace();
    final object = <String, Object?>{};
    if (_consume(0x7d)) return object;

    while (true) {
      _skipWhitespace();
      if (!_consume(0x22)) _fail();
      final key = _parseStringBody();
      if (object.containsKey(key)) _fail();
      _skipWhitespace();
      if (!_consume(0x3a)) _fail();
      object[key] = _parseValue(depth + 1);
      _skipWhitespace();
      if (_consume(0x7d)) return object;
      if (!_consume(0x2c)) _fail();
    }
  }

  List<Object?> _parseArray(int depth) {
    _index++;
    _skipWhitespace();
    final array = <Object?>[];
    if (_consume(0x5d)) return array;

    while (true) {
      array.add(_parseValue(depth + 1));
      _skipWhitespace();
      if (_consume(0x5d)) return array;
      if (!_consume(0x2c)) _fail();
    }
  }

  String _parseString() {
    if (!_consume(0x22)) _fail();
    return _parseStringBody();
  }

  String _parseStringBody() {
    final buffer = StringBuffer();
    while (_index < source.length) {
      final code = source.codeUnitAt(_index++);
      if (code == 0x22) return buffer.toString();
      if (code < 0x20) _fail();
      if (code != 0x5c) {
        if (_isHighSurrogate(code)) {
          if (_index >= source.length ||
              !_isLowSurrogate(source.codeUnitAt(_index))) {
            _fail();
          }
          buffer.writeCharCode(code);
          buffer.writeCharCode(source.codeUnitAt(_index++));
          continue;
        }
        if (_isLowSurrogate(code)) _fail();
        buffer.writeCharCode(code);
        continue;
      }
      if (_index >= source.length) _fail();
      final escape = source.codeUnitAt(_index++);
      switch (escape) {
        case 0x22 || 0x2f || 0x5c:
          buffer.writeCharCode(escape);
        case 0x62:
          buffer.write('\b');
        case 0x66:
          buffer.write('\f');
        case 0x6e:
          buffer.write('\n');
        case 0x72:
          buffer.write('\r');
        case 0x74:
          buffer.write('\t');
        case 0x75:
          final codeUnit = _parseHexCodeUnit();
          if (_isHighSurrogate(codeUnit)) {
            if (_index + 2 > source.length ||
                source.codeUnitAt(_index++) != 0x5c ||
                source.codeUnitAt(_index++) != 0x75) {
              _fail();
            }
            final low = _parseHexCodeUnit();
            if (!_isLowSurrogate(low)) _fail();
            buffer.writeCharCode(codeUnit);
            buffer.writeCharCode(low);
          } else {
            if (_isLowSurrogate(codeUnit)) _fail();
            buffer.writeCharCode(codeUnit);
          }
        default:
          _fail();
      }
    }
    _fail();
  }

  int _parseHexCodeUnit() {
    if (_index + 4 > source.length) _fail();
    var value = 0;
    for (var count = 0; count < 4; count++) {
      final digit = _hexValue(source.codeUnitAt(_index++));
      if (digit < 0) _fail();
      value = (value << 4) | digit;
    }
    return value;
  }

  num _parseNumber() {
    final start = _index;
    _consume(0x2d);
    if (_consume(0x30)) {
      if (_isDigit(_peek())) _fail();
    } else if (!_consumeDigits()) {
      _fail();
    }
    if (_consume(0x2e) && !_consumeDigits()) _fail();
    if (_peek() == 0x65 || _peek() == 0x45) {
      _index++;
      _consume(0x2b) || _consume(0x2d);
      if (!_consumeDigits()) _fail();
    }
    try {
      return num.parse(source.substring(start, _index));
    } on FormatException {
      _fail();
    }
  }

  Object? _parseLiteral(String literal, Object? value) {
    if (_index + literal.length > source.length ||
        source.substring(_index, _index + literal.length) != literal) {
      _fail();
    }
    _index += literal.length;
    return value;
  }

  bool _consumeDigits() {
    final start = _index;
    while (_isDigit(_peek())) {
      _index++;
    }
    return _index > start;
  }

  bool _consume(int code) {
    if (_peek() != code) return false;
    _index++;
    return true;
  }

  int _peek() => _index < source.length ? source.codeUnitAt(_index) : -1;

  void _skipWhitespace() {
    while (switch (_peek()) {
      0x20 || 0x09 || 0x0a || 0x0d => true,
      _ => false,
    }) {
      _index++;
    }
  }

  Never _fail() => throw const FormatException('Invalid JSON');

  static bool _isDigit(int code) => code >= 0x30 && code <= 0x39;

  static bool _isHighSurrogate(int code) => code >= 0xd800 && code <= 0xdbff;

  static bool _isLowSurrogate(int code) => code >= 0xdc00 && code <= 0xdfff;

  static int _hexValue(int code) {
    if (code >= 0x30 && code <= 0x39) return code - 0x30;
    if (code >= 0x41 && code <= 0x46) return code - 0x41 + 10;
    if (code >= 0x61 && code <= 0x66) return code - 0x61 + 10;
    return -1;
  }
}

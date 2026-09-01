import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/native_invite_link.dart';

void main() {
  group('parseNativeInviteLink', () {
    test('accepts only the exact native invite URI contract', () {
      // Given
      final uri = Uri.parse(
        'com.beomseok.moyeo://trips/invite/abcdefghijklmnopqrstuv',
      );

      // When
      final result = parseNativeInviteLink(uri);

      // Then
      expect(result?.token, 'abcdefghijklmnopqrstuv');
    });

    test('rejects malformed, external, and decorated invite URIs', () {
      // Given
      final invalidUris = <Uri>[
        Uri.parse('https://moyeo.example/trips/invite/abcdefghijklmnopqrstuv'),
        Uri.parse('com.beomseok.moyeo://other/invite/abcdefghijklmnopqrstuv'),
        Uri.parse('com.beomseok.moyeo://trips/invite/short'),
        Uri.parse(
          'com.beomseok.moyeo://trips/invite/abcdefghijklmnopqrstuv?next=/',
        ),
        Uri.parse(
          'com.beomseok.moyeo://trips/invite/abcdefghijklmnopqrstuv#token',
        ),
        Uri.parse(
          'com.beomseok.moyeo://trips/invite/abcdefghijklmnopqrstuv/extra',
        ),
      ];

      // When
      final results = invalidUris.map(parseNativeInviteLink);

      // Then
      expect(results, everyElement(isNull));
    });
  });
}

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

    test('accepts the canonical HTTPS invite contract', () {
      final result = parseInviteLink(
        Uri.parse(
          'https://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv',
        ),
      );

      expect(result?.token, 'abcdefghijklmnopqrstuv');
    });

    test('accepts a legacy HTTPS invite path on the canonical host', () {
      final result = parseInviteLink(
        Uri.parse(
          'https://moyeo-invite.pages.dev/trips/invite/abcdefghijklmnopqrstuv',
        ),
      );

      expect(result?.token, 'abcdefghijklmnopqrstuv');
    });

    test('parses manual entry as an exact token or supported full link', () {
      expect(
        parseInviteInput('  abcdefghijklmnopqrstuv  ')?.token,
        'abcdefghijklmnopqrstuv',
      );
      expect(
        parseInviteInput(
          'https://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv',
        )?.token,
        'abcdefghijklmnopqrstuv',
      );
      expect(parseInviteInput('550e8400-e29b-41d4-a716-446655440000'), isNull);
    });

    test('allowlists the exact production host and rejects the provisional host', () {
      expect(
        parseInviteLink(
          Uri.parse(
            'https://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv',
          ),
        ),
        isNotNull,
      );
      expect(
        parseInviteLink(
          Uri.parse(
            'https://beomq.github.io/invite/?token=abcdefghijklmnopqrstuv',
          ),
        ),
        isNull,
      );
    });

    test('supports an injected exact HTTPS host boundary', () {
      const parser = InviteLinkParser(httpsHost: 'invite.example.com');

      expect(
        parser.parse(
          Uri.parse(
            'https://invite.example.com/invite/?token=abcdefghijklmnopqrstuv',
          ),
        ),
        isNotNull,
      );
      expect(
        parser.parse(
          Uri.parse(
            'https://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv',
          ),
        ),
        isNull,
      );
    });

    test('rejects malformed, external, and decorated invite URIs', () {
      // Given
      final invalidUris = <Uri>[
        Uri.parse('https://moyeo.example/trips/invite/abcdefghijklmnopqrstuv'),
        Uri.parse(
          'http://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv',
        ),
        Uri.parse('https://evil.example/invite/?token=abcdefghijklmnopqrstuv'),
        Uri.parse(
          'https://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv&next=/',
        ),
        Uri.parse(
          'https://moyeo-invite.pages.dev/invite?token=abcdefghijklmnopqrstuv',
        ),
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

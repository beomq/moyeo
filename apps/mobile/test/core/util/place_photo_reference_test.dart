import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/place_photo_reference.dart';

void main() {
  group('resolvePlacePhotoReference', () {
    test('treats an http cover as a directly displayable URL', () {
      // Given
      const cover = 'https://images.example/cover.jpg';

      // When
      final reference = resolvePlacePhotoReference(coverImage: cover);

      // Then
      expect(reference.displayUrl, cover);
      expect(reference.photoName, isNull);
    });

    test('extracts the Google photo name from a legacy web proxy path', () {
      // Given
      const cover = '/api/places/photo?name=places/ChIJ_abc/photos/ref_123';

      // When
      final reference = resolvePlacePhotoReference(coverImage: cover);

      // Then
      expect(reference.photoName, 'places/ChIJ_abc/photos/ref_123');
      expect(reference.displayUrl, isNull);
    });

    test('decodes a percent-encoded legacy proxy photo name', () {
      // Given
      const cover =
          '/api/places/photo?name=places%2FChIJ_abc%2Fphotos%2Fref_123&maxWidthPx=800';

      // When
      final reference = resolvePlacePhotoReference(coverImage: cover);

      // Then
      expect(reference.photoName, 'places/ChIJ_abc/photos/ref_123');
    });

    test('keeps a bare Google photo name as a signable reference', () {
      // Given
      const cover = 'places/ChIJ_abc/photos/ref_123';

      // When
      final reference = resolvePlacePhotoReference(coverImage: cover);

      // Then
      expect(reference.photoName, cover);
      expect(reference.storagePath, isNull);
    });

    test('routes a storage object path to storage rather than signing', () {
      // Given
      const cover = 'trips/trip-1/photos/photo-1/original.webp';

      // When
      final reference = resolvePlacePhotoReference(coverImage: cover);

      // Then
      expect(reference.storagePath, cover);
      expect(reference.photoName, isNull);
    });

    test('never derives a photo name from an arbitrary place label', () {
      // Given
      const placeLabel = '경복궁';

      // When
      final reference = resolvePlacePhotoReference(coverImage: placeLabel);

      // Then
      expect(reference.photoName, isNull);
      expect(reference.displayUrl, isNull);
      expect(reference.storagePath, isNull);
    });

    test('returns an empty reference for blank input', () {
      // Given
      const cover = '   ';

      // When
      final reference = resolvePlacePhotoReference(coverImage: cover);

      // Then
      expect(reference.isEmpty, isTrue);
    });
  });

  group('googlePhotoNameFromUnsignedUrl', () {
    test('extracts a photo name from a legacy Edge Function URL', () {
      // Given
      const url =
          'https://project.supabase.co/functions/v1/google-places'
          '?action=photo&name=places%2FChIJ_abc%2Fphotos%2Fref_123';

      // When / Then
      expect(
        googlePhotoNameFromUnsignedUrl(url),
        'places/ChIJ_abc/photos/ref_123',
      );
    });

    test('does not re-sign an already signed photo URL', () {
      // Given
      const url =
          'https://project.supabase.co/functions/v1/google-places'
          '?action=photo&name=places%2FChIJ_abc%2Fphotos%2Fref_123'
          '&expiry=2000000000&nonce=00112233445566778899aabbccddeeff'
          '&signature=abcdefghijklmnopqrstuvwxyzABCDEFGH123456789';

      // When / Then
      expect(googlePhotoNameFromUnsignedUrl(url), isNull);
    });
  });
}

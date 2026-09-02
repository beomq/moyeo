import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/providers/place_photo_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/place_photo_image.dart';

void main() {
  group('PlacePhotoImage', () {
    testWidgets('requests a signed URL for a stored Google photo name', (
      tester,
    ) async {
      // Given
      const photoName = 'places/ChIJ_abc/photos/ref_123';
      final requested = <String>[];

      // When
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            signedPlacePhotoProvider.overrideWith((ref, name) async {
              requested.add(name);
              return const GooglePlacesPhotoUrls(
                urls: {photoName: 'https://signed.example/photo'},
                headers: {'Authorization': 'Bearer token'},
              );
            }),
          ],
          child: const MaterialApp(
            home: PlacePhotoImage(coverImage: photoName, width: 80, height: 80),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Then
      expect(requested, [photoName]);
    });

    testWidgets('never requests signing for an arbitrary place label', (
      tester,
    ) async {
      // Given
      var signCalls = 0;

      // When
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            signedPlacePhotoProvider.overrideWith((ref, name) async {
              signCalls += 1;
              return GooglePlacesPhotoUrls.empty;
            }),
          ],
          child: const MaterialApp(
            home: PlacePhotoImage(
              coverImage: '경복궁',
              width: 80,
              height: 80,
              fallback: Text('placeholder'),
            ),
          ),
        ),
      );
      await tester.pump();

      // Then
      expect(signCalls, 0);
      expect(find.text('placeholder'), findsOneWidget);
    });

    testWidgets('renders the fallback while a signed URL is unavailable', (
      tester,
    ) async {
      // Given
      const photoName = 'places/ChIJ_abc/photos/ref_123';

      // When
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            signedPlacePhotoProvider.overrideWith(
              (ref, name) async => GooglePlacesPhotoUrls.empty,
            ),
          ],
          child: const MaterialApp(
            home: PlacePhotoImage(
              coverImage: photoName,
              width: 80,
              height: 80,
              fallback: Text('placeholder'),
            ),
          ),
        ),
      );
      await tester.pump();

      // Then
      expect(find.text('placeholder'), findsOneWidget);
    });

    testWidgets('renders the fallback when signing fails', (tester) async {
      // Given
      const photoName = 'places/ChIJ_abc/photos/ref_123';

      // When
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            signedPlacePhotoProvider.overrideWith(
              (ref, name) async => throw Exception('signing failed'),
            ),
          ],
          child: const MaterialApp(
            home: PlacePhotoImage(
              coverImage: photoName,
              width: 80,
              height: 80,
              fallback: Text('placeholder'),
            ),
          ),
        ),
      );
      await tester.pump();

      // Then
      expect(find.text('placeholder'), findsOneWidget);
    });
  });

  testWidgets('AppNetworkImage upgrades a legacy unsigned Google photo URL', (
    tester,
  ) async {
    // Given
    const photoName = 'places/ChIJ_abc/photos/ref_123';
    final requested = <String>[];

    // When
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          signedPlacePhotoProvider.overrideWith((ref, name) async {
            requested.add(name);
            return const GooglePlacesPhotoUrls(
              urls: {photoName: 'https://signed.example/photo'},
              headers: {'Authorization': 'Bearer token'},
            );
          }),
        ],
        child: MaterialApp(
          home: AppNetworkImage(
            imageUrl:
                'https://project.supabase.co/functions/v1/google-places'
                '?action=photo&name=${Uri.encodeComponent(photoName)}',
            width: 80,
            height: 80,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // Then
    expect(requested, [photoName]);
  });
}

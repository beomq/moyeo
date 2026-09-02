import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';

/// Exchanges a Google Places photo name for a short-lived signed URL.
///
/// The family key is the photo name itself so that repeated widget rebuilds
/// reuse one in-flight request instead of re-signing on every frame. Signed
/// URLs are user-scoped and expire quickly, so they are resolved at render
/// time and never persisted alongside the schedule or place record.
final signedPlacePhotoProvider = FutureProvider.autoDispose
    .family<GooglePlacesPhotoUrls, String>((ref, photoName) async {
      if (photoName.isEmpty) return GooglePlacesPhotoUrls.empty;
      final repository = ref.watch(tripRepositoryProvider);
      final result = await repository.signGooglePlacePhotos([photoName]);
      return result.when(
        success: (urls) => urls,
        failure: (_) => GooglePlacesPhotoUrls.empty,
      );
    });

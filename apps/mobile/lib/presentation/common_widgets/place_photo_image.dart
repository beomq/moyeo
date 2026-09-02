import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/core/util/place_photo_reference.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/data/providers/place_photo_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';

/// Renders a stored place cover value.
///
/// Google Places photos require a per-user signed URL from the Edge Function,
/// so a stored photo name is exchanged here instead of being pasted into a URL
/// by each screen.
class PlacePhotoImage extends ConsumerWidget {
  const PlacePhotoImage({
    super.key,
    required this.coverImage,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.fallback,
  });

  final String? coverImage;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reference = resolvePlacePhotoReference(coverImage: coverImage);

    if (reference.displayUrl != null) {
      return _image(reference.displayUrl!, null);
    }

    if (reference.storagePath != null) {
      return _image(toPublicStorageUrl(reference.storagePath!), null);
    }

    final photoName = reference.photoName;
    if (photoName == null) return _fallback();

    final signed = ref.watch(signedPlacePhotoProvider(photoName));
    return signed.maybeWhen(
      data: (photos) {
        final url = photos.urlFor(photoName);
        return url == null ? _fallback() : _image(url, photos.headers);
      },
      orElse: _fallback,
    );
  }

  Widget _image(String url, Map<String, String>? headers) {
    return AppNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: fit,
      borderRadius: borderRadius,
      httpHeaders: headers,
      placeholder: fallback,
      errorWidget: fallback,
    );
  }

  Widget _fallback() => fallback ?? const SizedBox.shrink();
}

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';

final tripCoverRevisionProvider = Provider.family<Object, String>(
  (_, _) => Object(),
);

/// Only mounted consumers retain bytes. No bearer URL, disk image cache or
/// eager download for every trip in the inventory.
final tripCoverBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, ({String tripId, String path})>((ref, key) async {
      final viewer = ref.watch(currentWorkspaceViewerProvider);
      ref.watch(tripCoverRevisionProvider(key.tripId));
      if (viewer == null) throw Exception('로그인 세션이 만료되었습니다.');
      var active = true;
      Timer? expiry;
      ref.onDispose(() {
        active = false;
        expiry?.cancel();
      });
      final bytes = await ref
          .watch(tripRepositoryProvider)
          .downloadTripCover(key.tripId, key.path, viewer.userId);
      if (!active || ref.read(currentWorkspaceViewerProvider) != viewer) {
        throw Exception('로그인 사용자가 변경되었습니다.');
      }
      expiry = Timer(const Duration(minutes: 5), ref.invalidateSelf);
      return bytes;
    });

class TripCoverImage extends ConsumerWidget {
  const TripCoverImage({
    super.key,
    required this.tripId,
    required this.imageUrl,
    required this.width,
    required this.height,
    required this.fit,
    required this.errorWidget,
  });
  final String tripId;
  final String imageUrl;
  final double width;
  final double height;
  final BoxFit fit;
  final Widget errorWidget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = tripObjectPath(imageUrl);
    if (path == null) {
      return AppNetworkImage(
        imageUrl:
            imageUrl.startsWith('/api')
                ? imageUrl
                : toPublicStorageUrl(imageUrl),
        width: width,
        height: height,
        fit: fit,
        errorWidget: errorWidget,
      );
    }
    if (!validTripCover(tripId, path)) return errorWidget;
    final result = ref.watch(
      tripCoverBytesProvider((tripId: tripId, path: path)),
    );
    if (result.isLoading || result.hasError) return errorWidget;
    return Image.memory(
      result.requireValue,
      width: width,
      height: height,
      fit: fit,
      cacheHeight: (height * MediaQuery.devicePixelRatioOf(context)).ceil(),
      errorBuilder: (_, _, _) => errorWidget,
    );
  }
}

// ignore_for_file: prefer_const_constructors_in_immutables
import 'dart:io';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/core/util/place_photo_reference.dart';
import 'package:moyeo/core/util/trip_pictures.dart';
import 'package:moyeo/data/providers/place_photo_provider.dart';
import 'package:moyeo/presentation/common_widgets/image_decode.dart';

/// 공통 네트워크 이미지 위젯.
///
/// [CachedNetworkImage]를 감싸 메모리 캐시 크기를 논리 픽셀 * 디바이스 픽셀 비율로
/// 자동 계산해주며, `file://` 접두사를 가진 로컬 경로도 동일한 인터페이스로
/// 표시할 수 있다.
class AppNetworkImage extends ConsumerWidget {
  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget? placeholder;
  final Widget? errorWidget;
  final bool fullRes;
  final Map<String, String>? httpHeaders;

  AppNetworkImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholder,
    this.errorWidget,
    this.httpHeaders,
    this.fullRes = false,
  });

  /// 풀 해상도 이미지가 필요한 경우(예: 전체 화면 확대/축소 뷰어) 사용한다.
  AppNetworkImage.fullRes({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholder,
    this.errorWidget,
    this.httpHeaders,
  }) : fullRes = true;

  /// [CircleAvatar.backgroundImage]용 프로바이더.
  ///
  /// 아바타 크기(radius)에 맞게 캐시 크기를 조정해 메모리를 절약한다.
  static ImageProvider circleAvatarProvider({
    required String imageUrl,
    required double radius,
  }) {
    final view = PlatformDispatcher.instance.views.firstOrNull;
    final dpr = view?.devicePixelRatio ?? 1.0;
    final cacheSize = imagePixels(radius * 2, dpr);
    return providerFor(imageUrl, maxWidth: cacheSize, maxHeight: cacheSize);
  }

  /// A picture of our bucket is kept by its path; any other address as it is.
  static CachedNetworkImageProvider providerFor(
    String imageUrl, {
    int? maxWidth,
    int? maxHeight,
  }) {
    final path = tripPicturePath(imageUrl);
    return CachedNetworkImageProvider(
      path ?? imageUrl,
      cacheKey: path == null ? null : TripPictures.cacheKey(path),
      cacheManager: path == null ? null : TripPictures.shared?.cache,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photoName = googlePhotoNameFromUnsignedUrl(imageUrl);
    if (photoName != null) {
      final signed = ref.watch(signedPlacePhotoProvider(photoName));
      return signed.maybeWhen(
        data: (photos) {
          final signedUrl = photos.urlFor(photoName);
          return signedUrl == null
              ? _wrap(errorWidget ?? const SizedBox.shrink())
              : _wrap(_buildImage(context, signedUrl, photos.headers));
        },
        orElse: () => _wrap(placeholder ?? const SizedBox.shrink()),
      );
    }

    return _wrap(_buildImage(context, imageUrl, httpHeaders));
  }

  Widget _wrap(Widget image) {
    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: image);
    }
    return image;
  }

  Widget _buildImage(
    BuildContext context,
    String resolvedUrl,
    Map<String, String>? resolvedHeaders,
  ) {
    final int? cacheWidth;
    final int? cacheHeight;
    if (fullRes) {
      cacheWidth = null;
      cacheHeight = null;
    } else {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      cacheWidth =
          width != null && width! < double.infinity
              ? imagePixels(width!, dpr)
              : null;
      cacheHeight =
          height != null && height! < double.infinity
              ? imagePixels(height!, dpr)
              : null;
    }

    if (resolvedUrl.startsWith('file://')) {
      try {
        final filePath = Uri.parse(resolvedUrl).toFilePath();
        return Image.file(
          File(filePath),
          width: width,
          height: height,
          fit: fit,
          cacheWidth: cacheWidth,
          cacheHeight: cacheHeight,
          errorBuilder:
              errorWidget == null
                  ? null
                  : (context, error, stackTrace) => errorWidget!,
        );
      } catch (_) {
        return errorWidget ?? const SizedBox.shrink();
      }
    }

    final path = tripPicturePath(resolvedUrl);
    return CachedNetworkImage(
      imageUrl: path ?? resolvedUrl,
      cacheKey: path == null ? null : TripPictures.cacheKey(path),
      cacheManager: path == null ? null : TripPictures.shared?.cache,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: cacheWidth,
      memCacheHeight: cacheHeight,
      httpHeaders: resolvedHeaders,
      placeholder: placeholder == null ? null : (context, url) => placeholder!,
      errorWidget:
          errorWidget == null ? null : (context, url, error) => errorWidget!,
    );
  }
}

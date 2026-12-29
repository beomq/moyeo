import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/core/theme/press_mark.dart';

int associatedPhotoGridCrossAxisCountForWidth(double contentWidth) {
  const minTileWidth = 112.0;
  const spacing = 8.0;
  final rawCount =
      ((contentWidth + spacing) / (minTileWidth + spacing)).floor();
  return rawCount.clamp(3, 6).toInt();
}

/// 일정 사진 카드에 놓이는 사진. 화면 가까이 온 줄만 만든다.
class SchedulePhotoGrid extends StatelessWidget {
  const SchedulePhotoGrid({super.key, required this.photos});

  final List<Photo> photos;

  @override
  Widget build(BuildContext context) => SliverGrid.builder(
    gridDelegate: const _PhotoGridDelegate(),
    itemCount: photos.length,
    itemBuilder: (context, index) => _PhotoTile(photos[index]),
  );
}

class _PhotoGridDelegate extends SliverGridDelegate {
  const _PhotoGridDelegate();

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: associatedPhotoGridCrossAxisCountForWidth(
          constraints.crossAxisExtent,
        ),
        crossAxisSpacing: AppSpacing.s8,
        mainAxisSpacing: AppSpacing.s8,
      ).getLayout(constraints);

  @override
  bool shouldRelayout(_PhotoGridDelegate oldDelegate) => false;
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile(this.photo);

  final Photo photo;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final imageUrl =
        photo.thumbnailUrl.isNotEmpty ? photo.thumbnailUrl : photo.displayUrl;

    return PressInk(
      over: true,
      onTap: () => _enlarge(context),
      decoration: BoxDecoration(borderRadius: AppDecorations.borderMedium),
      child: ClipRRect(
        borderRadius: AppDecorations.borderMedium,
        child: LayoutBuilder(
          builder:
              (context, tile) => AppNetworkImage(
                imageUrl: imageUrl,
                width: tile.maxWidth,
                height: tile.maxHeight,
                fit: BoxFit.cover,
                placeholder: Container(
                  color:
                      isDark ? AppCard.darkElevatedSurface : colors.background,
                  child: const Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
                errorWidget: Container(
                  color: colors.border,
                  child: const Icon(Icons.broken_image),
                ),
              ),
        ),
      ),
    );
  }

  void _enlarge(BuildContext context) {
    final fullImageUrl =
        photo.displayUrl.isNotEmpty ? photo.displayUrl : photo.thumbnailUrl;
    showDialog(
      context: context,
      builder:
          (context) => Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: EdgeInsets.all(AppSpacing.s10),
            child: Stack(
              alignment: Alignment.center,
              children: [
                InteractiveViewer(
                  child: AppNetworkImage.fullRes(
                    imageUrl: fullImageUrl,
                    placeholder: const Center(
                      child: CircularProgressIndicator(),
                    ),
                    errorWidget: const Icon(Icons.error),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: TouchArea(
                    padding: const EdgeInsets.all(AppSpacing.s2),
                    child: TouchTarget(
                      child: CircleAvatar(
                        backgroundColor: Colors.black54,
                        child: IconButton(
                          style: const ButtonStyle().pressedWith(
                            PressMark.onStrong,
                          ),
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
    );
  }
}

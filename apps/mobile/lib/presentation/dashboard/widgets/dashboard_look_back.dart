import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart'
    show WorkspaceSection;
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/app_skeleton.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/photos/screens/trip_photos_tab.dart'
    show showTripPhoto;
import 'package:moyeo/presentation/photos/viewmodels/trip_days.dart';
import 'package:moyeo/presentation/photos/widgets/trip_day_title.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

/// 마친 여행의 홈: 하루마다 사진 한 줄과 다녀온 곳.
class DashboardLookBack extends ConsumerStatefulWidget {
  const DashboardLookBack({
    super.key,
    required this.workspace,
    required this.onViewPhotos,
  });

  final TripWorkspace workspace;
  final VoidCallback? onViewPhotos;

  @override
  ConsumerState<DashboardLookBack> createState() => _DashboardLookBackState();
}

class _DashboardLookBackState extends ConsumerState<DashboardLookBack> {
  @override
  void initState() {
    super.initState();
    // 사진은 사진 탭을 열 때만 읽었다. 마친 여행의 홈은 사진이 먼저라서 여기서 읽는다.
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(
            currentUserTripWorkspaceProvider(widget.workspace.trip.id).notifier,
          )
          .ensurePhotos();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final status = ref.watch(
      workspaceReadStatusProvider(widget.workspace.trip.id),
    );
    final failed = status.failed.contains(WorkspaceSection.photos);
    final loaded = status.photosLoaded || failed;
    final (:days, undated: _) = tripDays(widget.workspace);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final day in days)
          if (day.stops.isNotEmpty || day.others.isNotEmpty) ...[
            TripDayTitle(day),
            Gaps.h10,
            _strip(context, day, loaded),
            Gaps.h10,
            Text(
              [for (final s in day.stops) s.stop.title].join(', '),
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textPrimary,
                height: 1.6,
              ),
            ),
            Gaps.h24,
          ],
        if (failed)
          Center(
            child: TextButton(
              onPressed:
                  () =>
                      ref
                          .read(
                            currentUserTripWorkspaceProvider(
                              widget.workspace.trip.id,
                            ).notifier,
                          )
                          .retryFailedReads(),
              child: const Text('사진 다시 불러오기'),
            ),
          )
        else if (loaded && widget.workspace.photos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s16),
            child: CustomButton.outlined(
              text: '사진 ${widget.workspace.photos.length}장 모두 보기',
              size: ButtonSize.medium,
              onPressed: () => widget.onViewPhotos?.call(),
            ),
          ),
      ],
    );
  }

  Widget _strip(BuildContext context, TripDay day, bool loaded) {
    if (!loaded) return const AppSkeleton(height: 148);
    final photos = [
      for (final s in day.stops)
        for (final photo in s.photos) (photo, s.stop.title),
      for (final photo in day.others) (photo, null),
    ];
    if (photos.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 148,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        // 다음 사진이 화면 끝까지 이어져 옆으로 더 있음을 알린다.
        clipBehavior: Clip.none,
        itemCount: photos.length,
        separatorBuilder: (_, _) => Gaps.w8,
        itemBuilder: (context, index) {
          final (photo, title) = photos[index];
          return SizedBox(
            width: index == 0 ? 196 : 124,
            child: Semantics(
              button: true,
              label: title == null ? '사진 크게 보기' : '$title 사진 크게 보기',
              excludeSemantics: true,
              onTap: () => showTripPhoto(context, widget.workspace, photo),
              child: PressInk(
                over: true,
                onTap: () => showTripPhoto(context, widget.workspace, photo),
                decoration: BoxDecoration(
                  borderRadius: AppDecorations.borderLarge,
                ),
                child: ClipRRect(
                  borderRadius: AppDecorations.borderLarge,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AppNetworkImage(
                        imageUrl: photo.thumbnailUrl,
                        fit: BoxFit.cover,
                      ),
                      if (title != null)
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(10, 22, 10, 8),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0),
                                  Colors.black.withValues(alpha: .62),
                                ],
                              ),
                            ),
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

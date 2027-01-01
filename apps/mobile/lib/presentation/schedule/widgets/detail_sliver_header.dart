import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/schedule/widgets/edit_schedule_bottom_sheet.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/place_photo_image.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class DetailSliverHeader extends ConsumerStatefulWidget {
  final ScheduleItem schedule;
  final TripWorkspace workspace;
  final String? heroImageUrl;
  final String heroCoverRef;
  final bool canEditOrDelete;
  final bool isViewer;
  final Place? associatedPlace;

  const DetailSliverHeader({
    super.key,
    required this.schedule,
    required this.workspace,
    required this.heroImageUrl,
    this.heroCoverRef = '',
    required this.canEditOrDelete,
    required this.isViewer,
    required this.associatedPlace,
  });

  @override
  ConsumerState<DetailSliverHeader> createState() => _DetailSliverHeaderState();
}

class _DetailSliverHeaderState extends ConsumerState<DetailSliverHeader> {
  bool _uploadingPhoto = false;

  Future<void> _uploadPlaceCoverImage(Place place) async {
    final image = await sl<ImagePickerService>().pickFromGallery(
      imageQuality: 85,
    );
    if (image == null) return;

    setState(() => _uploadingPhoto = true);

    try {
      final result = await sl<TripRepository>().uploadPlaceCoverImage(
        tripId: widget.workspace.trip.id,
        placeId: place.id,
        file: image,
        originalMemo: place.memo,
      );
      result.when(
        success: (newMemo) async {
          await ref
              .read(
                currentUserTripWorkspaceProvider(
                  widget.workspace.trip.id,
                ).notifier,
              )
              .loadWorkspace(widget.workspace.trip.id);

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('장소 대표 이미지가 업로드되었습니다.')),
            );
          }
        },
        failure: (error) {
          throw error;
        },
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('대표 이미지를 올리지 못했어요. 잠시 후 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _uploadingPhoto = false);
      }
    }
  }

  Future<void> _deleteSchedule(String id) async {
    final result = await ref
        .read(tripScheduleViewModelProvider(widget.workspace.trip.id).notifier)
        .deleteSchedule(id);

    if (!mounted) return;
    result.when(
      success: (_) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('일정이 삭제되었습니다.')));
        context.pop();
      },
      failure:
          (_) => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('일정을 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.')),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SliverAppBar(
      expandedHeight:
          widget.heroImageUrl != null || widget.heroCoverRef.isNotEmpty
              ? 260.0
              : 120.0,
      floating: false,
      pinned: true,
      backgroundColor: colors.primary,
      elevation: 0,
      scrolledUnderElevation: 0,
      iconTheme: const IconThemeData(color: Colors.white),
      leading:
          ModalRoute.of(context)?.impliesAppBarDismissal ?? false
              ? BackButton(
                style: const ButtonStyle().pressedWith(PressMark.onStrong),
              )
              : null,
      actions: [
        if (widget.canEditOrDelete && !widget.isViewer) ...[
          Padding(
            padding: EdgeInsets.only(right: AppSpacing.s8),
            child: _HeaderIconButton(
              icon: Icons.edit_rounded,
              onTap:
                  () => EditScheduleBottomSheet.show(
                    context: context,
                    tripId: widget.workspace.trip.id,
                    schedule: widget.schedule,
                    places: widget.workspace.places,
                  ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(right: AppSpacing.s8),
            child: _HeaderIconButton(
              icon: Icons.delete_outline_rounded,
              onTap: () {
                showDialog(
                  context: context,
                  builder:
                      (context) => AlertDialog(
                        backgroundColor: colors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderLarge,
                        ),
                        title: Text(
                          '일정 삭제',
                          style: AppTextStyles.titleMedium.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        content: Text(
                          '정말로 이 일정을 삭제하시겠습니까?',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(
                              '취소',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.pop(context);
                              _deleteSchedule(widget.schedule.id);
                            },
                            child: Text(
                              '삭제',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: colors.danger,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                );
              },
            ),
          ),
        ],
      ],
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.heroImageUrl != null)
              AppNetworkImage(
                imageUrl: widget.heroImageUrl!,
                width: MediaQuery.of(context).size.width,
                height: 260.0,
                fit: BoxFit.cover,
                placeholder: Container(
                  color:
                      isDark ? AppCard.darkElevatedSurface : colors.background,
                ),
                errorWidget: Container(color: colors.primary),
              )
            else if (widget.heroCoverRef.isNotEmpty)
              PlacePhotoImage(
                coverImage: widget.heroCoverRef,
                width: MediaQuery.of(context).size.width,
                height: 260.0,
                fit: BoxFit.cover,
                fallback: Container(color: colors.primary),
              )
            else
              Container(color: colors.primary),
            // Top shadow gradient for Appbar back button
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 90,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black.withAlpha(120), Colors.transparent],
                  ),
                ),
              ),
            ),
            // Bottom gradient overlay
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: 100,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black.withAlpha(160)],
                  ),
                ),
              ),
            ),
            // Floating upload place image trigger
            if (widget.associatedPlace != null &&
                widget.canEditOrDelete &&
                !widget.isViewer)
              Positioned(
                left: 0,
                right: 0,
                bottom: 14,
                child: WorkspaceContent(
                  child: Align(
                    alignment: Alignment.centerRight,
                    heightFactor: 1,
                    child: TouchArea(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.s2,
                        AppSpacing.s2,
                        AppSpacing.s16,
                        AppSpacing.s2,
                      ),
                      child: TouchTarget(
                        child: PressInk(
                          onTap:
                              () => _uploadPlaceCoverImage(
                                widget.associatedPlace!,
                              ),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(130),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withAlpha(60),
                              width: 1,
                            ),
                          ),
                          canRequestFocus: true,
                          enableFeedback: true,
                          child: Padding(
                            padding: EdgeInsets.all(AppSpacing.s10),
                            child:
                                _uploadingPhoto
                                    ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2,
                                      ),
                                    )
                                    : const Icon(
                                      Icons.camera_alt_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                          ),
                        ),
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

class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _HeaderIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TouchArea(
      padding: const EdgeInsets.all(AppSpacing.s4),
      child: TouchTarget(
        child: Material(
          color: Colors.black.withAlpha(90),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            highlightColor: PressMark.onStrong,
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.s8),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
          ),
        ),
      ),
    );
  }
}

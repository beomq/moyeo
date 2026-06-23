import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/schedule/widgets/edit_schedule_bottom_sheet.dart';

class DetailSliverHeader extends ConsumerStatefulWidget {
  final ScheduleItem schedule;
  final TripWorkspace workspace;
  final String? heroImageUrl;
  final bool canEditOrDelete;
  final bool isViewer;
  final Place? associatedPlace;

  const DetailSliverHeader({
    super.key,
    required this.schedule,
    required this.workspace,
    required this.heroImageUrl,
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
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (image == null) return;

    setState(() => _uploadingPhoto = true);

    try {
      final file = File(image.path);
      final tripRepo = sl<TripRepository>();
      final result = await tripRepo.uploadPlaceCoverImage(
        tripId: widget.workspace.trip.id,
        placeId: place.id,
        file: file,
        originalMemo: place.memo,
      );

      result.when(
        success: (newMemo) async {
          await ref
              .read(
                tripWorkspaceViewModelProvider(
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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('대표 이미지 업로드 실패: $e')));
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
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('일정 삭제 실패: $error'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SliverAppBar(
      expandedHeight: widget.heroImageUrl != null ? 260.0 : 120.0,
      floating: false,
      pinned: true,
      backgroundColor: colors.primary,
      elevation: 0,
      scrolledUnderElevation: 0,
      iconTheme: const IconThemeData(color: Colors.white),
      actions: [
        if (widget.canEditOrDelete && !widget.isViewer) ...[
          Padding(
            padding: EdgeInsets.only(right: AppSpacing.s4),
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
            padding: EdgeInsets.only(right: AppSpacing.s12),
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
              CachedNetworkImage(
                imageUrl: widget.heroImageUrl!,
                fit: BoxFit.cover,
                placeholder:
                    (context, url) => Container(
                      color:
                          isDark
                              ? AppCard.darkElevatedSurface
                              : colors.background,
                    ),
                errorWidget:
                    (context, url, err) => Container(color: colors.primary),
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
                right: 16,
                bottom: 16,
                child: InkWell(
                  onTap: () => _uploadPlaceCoverImage(widget.associatedPlace!),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: EdgeInsets.all(AppSpacing.s10),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(130),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withAlpha(60),
                        width: 1,
                      ),
                    ),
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: AppSpacing.all8,
        decoration: BoxDecoration(
          color: Colors.black.withAlpha(90),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }
}

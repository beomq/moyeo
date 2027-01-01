import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/presentation/workspace/viewmodels/public_expense_totals.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_badges.dart';
import 'package:moyeo/presentation/schedule/widgets/photo_upload_section.dart';
import 'package:moyeo/presentation/schedule/widgets/place_ratings_section.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:moyeo/core/theme/press_mark.dart';

// Extracted sheet & widgets imports
import 'package:moyeo/presentation/schedule/widgets/add_link_bottom_sheet.dart';
import 'package:moyeo/presentation/schedule/widgets/detail_sliver_header.dart';
import 'package:moyeo/presentation/schedule/widgets/detail_schedule_info_card.dart';
import 'package:moyeo/presentation/schedule/widgets/detail_bottom_action_bar.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class TripScheduleDetailScreen extends ConsumerStatefulWidget {
  final String tripId;
  final String scheduleId;

  const TripScheduleDetailScreen({
    super.key,
    required this.tripId,
    required this.scheduleId,
  });

  @override
  ConsumerState<TripScheduleDetailScreen> createState() =>
      _TripScheduleDetailScreenState();
}

class _TripScheduleDetailScreenState
    extends ConsumerState<TripScheduleDetailScreen> {
  String? get _currentUserId => ref.read(currentUserProvider)?.id;

  (WorkspaceViewerIdentity?, String, String)? _requested;

  /// 사진을 한 번 보여 준 뒤에는 새 목록을 읽는 동안에도 화면을 비우지 않는다.
  bool _photosShown = false;
  ProviderSubscription<SettlementController>? _ledgerLease;

  Future<void> _load(WorkspaceViewerIdentity? viewer) async {
    if (viewer == null) return;
    final id = widget.tripId;
    final scheduleId = widget.scheduleId;
    final vm = ref.read(currentUserTripWorkspaceProvider(id).notifier);
    final result = await vm.ensureHome();
    if (!mounted ||
        widget.tripId != id ||
        widget.scheduleId != scheduleId ||
        viewer != ref.read(currentWorkspaceViewerProvider)) {
      return;
    }
    final schedule = result.when(
      success: (w) => w.schedules.where((s) => s.id == scheduleId).firstOrNull,
      failure: (_) => null,
    );
    if (schedule == null) return;
    final reopenExpenses =
        schedule.status != 'wishlist' &&
        ref
            .read(workspaceReadStatusProvider(id))
            .canWrite(WorkspaceSection.expenses);
    if (schedule.status != 'wishlist') {
      // Keep the explicit read alive while the independent photo load finishes.
      _ledgerLease ??= ref.listenManual(
        settlementProvider(id).notifier,
        (_, _) {},
      );
      if (reopenExpenses) ref.invalidate(publicExpenseTotalsProvider(id));
    }
    final sections = await ref
        .read(currentUserTripWorkspaceProvider(id).notifier)
        .ensureSections({
          WorkspaceSection.photos,
          if (schedule.status != 'wishlist') WorkspaceSection.expenses,
        });
    // The section can still be loaded after an auto-disposed ledger lost
    // its cursor. Only this explicit detail entry needs the complete book.
    if (reopenExpenses &&
        mounted &&
        widget.tripId == id &&
        widget.scheduleId == scheduleId &&
        viewer == ref.read(currentWorkspaceViewerProvider) &&
        sections.when(success: (_) => true, failure: (_) => false)) {
      final ledger = ref.read(settlementProvider(id)).asData?.value;
      if (ledger == null || !ledger.current || !ledger.complete) {
        await ref.read(settlementProvider(id).notifier).loadAll();
      }
    }
  }

  String _getPlaceCoverPath(Place place) {
    final memo = place.memo;
    if (memo.startsWith('[coverImage:')) {
      final match = RegExp(r'^\[coverImage:\s*([^\]]+)\]').firstMatch(memo);
      if (match != null && match.groupCount >= 1) {
        return match.group(1) ?? '';
      }
    }
    return '';
  }

  String _getCategoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'food':
        return '🍔';
      case 'hotel':
      case 'lodging':
        return '🏨';
      case 'sightseeing':
      case 'attraction':
        return '🏰';
      case 'shopping':
        return '🛍️';
      case 'transport':
      case 'flight':
        return '✈️';
      default:
        return '📍';
    }
  }

  Future<void> _voteOnWishlist(String scheduleId, bool vote) async {
    final userId = _currentUserId;
    if (userId == null) return;
    final result = await ref
        .read(tripScheduleViewModelProvider(widget.tripId).notifier)
        .setWishlistVote(scheduleId: scheduleId, userId: userId, vote: vote);

    if (!mounted) return;
    result.when(
      success: (_) {},
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString()))),
    );
  }

  Future<void> _removeLink(ScheduleItem item, int index) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    final meta = parseScheduleMeta(item.description);
    final newLinks = List<Map<String, dynamic>>.from(meta.links);
    if (index < 0 || index >= newLinks.length) return;
    newLinks.removeAt(index);

    final newPacked = jsonEncode({
      ...editableScheduleDescription(item.description),
      'links': newLinks,
    });

    final tripRepo = sl<TripRepository>();
    final result = await tripRepo.updateSchedule(
      id: item.id,
      description: newPacked,
    );

    if (!mounted || viewer != ref.read(currentWorkspaceViewerProvider)) return;
    result.when(
      success: (_) async {
        await ref
            .read(currentUserTripWorkspaceProvider(widget.tripId).notifier)
            .refreshSections({WorkspaceSection.schedules}, afterWrite: true);
      },
      failure: (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('링크 삭제 실패: $error')));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(currentWorkspaceViewerProvider);
    final viewer =
        identity?.userId == ref.watch(currentUserProvider)?.id
            ? identity
            : null;
    final key = (viewer, widget.tripId, widget.scheduleId);
    if (_requested != key) {
      _ledgerLease?.close();
      _ledgerLease = null;
      _requested = key;
      _photosShown = false;
      _load(viewer);
    }
    if (viewer == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final status = ref.watch(workspaceReadStatusProvider(widget.tripId));
    final workspaceState = ref.watch(
      currentUserTripWorkspaceProvider(widget.tripId),
    );
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (status.failed.any(
      (section) =>
          section != WorkspaceSection.shopping &&
          section != WorkspaceSection.expenses,
    )) {
      return Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => _load(viewer),
            child: const Text('일정을 불러오지 못했어요. 다시 시도'),
          ),
        ),
      );
    }

    return workspaceState.when(
      initial:
          () => Scaffold(
            backgroundColor: colors.background,
            body: const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          ),
      loading:
          () => Scaffold(
            backgroundColor: colors.background,
            body: const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          ),
      error:
          (msg) => Scaffold(
            backgroundColor: colors.background,
            body: WorkspaceContent(child: Center(child: Text(msg))),
          ),
      success: (workspace) {
        if (!status.loaded.contains(WorkspaceSection.schedules)) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final schedule = workspace.schedules.firstWhere(
          (s) => s.id == widget.scheduleId,
          orElse:
              () => const ScheduleItem(
                id: '',
                tripId: '',
                title: '삭제된 일정',
                description: '',
                startAt: '',
                endAt: '',
                sortOrder: 0,
                createdBy: '',
                status: 'confirmed',
              ),
        );

        if (schedule.id.isEmpty) {
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarBrightness: Theme.of(context).brightness,
              statusBarIconBrightness:
                  isDark ? Brightness.light : Brightness.dark,
            ),
            child: Scaffold(
              backgroundColor: colors.background,
              body: const Center(child: Text('일정을 찾을 수 없거나 삭제됐어요.')),
            ),
          );
        }

        final isWishlist = schedule.status == 'wishlist';
        if (!isWishlist && status.failed.contains(WorkspaceSection.expenses)) {
          return Scaffold(
            body: Center(
              child: TextButton(
                onPressed:
                    () =>
                        ref
                            .read(
                              currentUserTripWorkspaceProvider(
                                widget.tripId,
                              ).notifier,
                            )
                            .retryFailedReads(),
                child: const Text('경비를 불러오지 못했어요. 다시 시도'),
              ),
            ),
          );
        }
        _photosShown |= status.photosLoaded;
        if (!_photosShown ||
            (!isWishlist &&
                !status.loaded.contains(WorkspaceSection.expenses))) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final associatedPlace =
            schedule.placeId != null
                ? workspace.places
                    .where((p) => p.id == schedule.placeId)
                    .firstOrNull
                : null;
        final totals =
            isWishlist
                ? null
                : ref.watch(publicExpenseTotalsProvider(widget.tripId));

        final votes =
            workspace.scheduleVotes
                .where((v) => v.scheduleId == schedule.id)
                .toList();
        final yesVotes = votes.where((v) => v.vote).length;
        final noVotes = votes.where((v) => !v.vote).length;

        final associatedPhotos =
            workspace.photos.where((p) => p.scheduleId == schedule.id).toList();
        final firstSchedulePhoto =
            associatedPhotos.isNotEmpty ? associatedPhotos.first : null;

        String? resolvedHeroImageUrl;
        String heroCoverRef = '';
        if (firstSchedulePhoto != null) {
          resolvedHeroImageUrl =
              firstSchedulePhoto.displayUrl.isNotEmpty
                  ? firstSchedulePhoto.displayUrl
                  : firstSchedulePhoto.thumbnailUrl;
        } else {
          final scheduleDesc = schedule.description;
          if (scheduleDesc.startsWith('{') && scheduleDesc.endsWith('}')) {
            try {
              final parsed = jsonDecode(scheduleDesc);
              final memoStr = parsed['memo'] as String? ?? '';
              final match = RegExp(
                r'^\[coverImage:\s*([^\]]+)\]',
              ).firstMatch(memoStr);
              if (match != null) heroCoverRef = match.group(1) ?? '';
            } catch (_) {}
          } else {
            final match = RegExp(
              r'^\[coverImage:\s*([^\]]+)\]',
            ).firstMatch(scheduleDesc);
            if (match != null) heroCoverRef = match.group(1) ?? '';
          }

          if (heroCoverRef.isEmpty && associatedPlace != null) {
            heroCoverRef = _getPlaceCoverPath(associatedPlace);
          }
        }

        final userMember = ref
            .watch(currentUserWorkspaceMemoProvider(widget.tripId))
            ?.memberFor(viewer.userId);
        final isViewer = userMember == null || userMember.role == 'viewer';
        final bool canEditOrDelete =
            userMember?.role == 'owner' || schedule.createdBy == _currentUserId;

        final meta = parseScheduleMeta(schedule.description);
        final dateStr = scheduleFullDateLabel(schedule);
        final timeStr = scheduleTimeLabel(schedule);

        return Scaffold(
          backgroundColor: colors.background,
          bottomNavigationBar: DetailBottomActionBar(
            schedule: schedule,
            workspace: workspace,
            isWishlist: isWishlist,
            isViewer: isViewer,
            currentUserId: _currentUserId,
          ),
          body: CustomScrollView(
            slivers: [
              DetailSliverHeader(
                schedule: schedule,
                workspace: workspace,
                heroImageUrl: resolvedHeroImageUrl,
                heroCoverRef: heroCoverRef,
                canEditOrDelete: canEditOrDelete,
                isViewer: isViewer,
                associatedPlace: associatedPlace,
              ),
              SliverToBoxAdapter(
                // 목록 안에 있을 때처럼 위쪽 글을 한 덩어리로 읽어 준다.
                child: IndexedSemantics(
                  index: 0,
                  child: RepaintBoundary(
                    child: WorkspaceContent(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.s16,
                          AppSpacing.s20,
                          AppSpacing.s16,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            DetailScheduleInfoCard(
                              schedule: schedule,
                              workspace: workspace,
                              dateStr: dateStr,
                              timeStr: timeStr,
                              meta: meta,
                              isWishlist: isWishlist,
                              canEditOrDelete: canEditOrDelete,
                              isViewer: isViewer,
                              currentUserId: _currentUserId,
                            ),
                            Gaps.h16,
                            if (isWishlist) ...[
                              _buildWishlistVoteCard(
                                colors,
                                isDark,
                                yesVotes,
                                noVotes,
                                votes,
                                workspace,
                                schedule,
                              ),
                              Gaps.h16,
                            ],
                            if (associatedPlace != null) ...[
                              _buildAssociatedPlaceCard(
                                colors,
                                associatedPlace,
                                isViewer,
                                workspace,
                                isWishlist,
                              ),
                              Gaps.h16,
                            ],
                            _buildShareLinksCard(
                              colors,
                              isDark,
                              meta,
                              schedule,
                              isViewer,
                            ),
                            Gaps.h16,
                            if (!isWishlist) ...[
                              _buildAssociatedExpensesCard(
                                colors,
                                totals,
                                schedule.id,
                              ),
                              Gaps.h16,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              WorkspaceSliverContent(
                sliver: SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s16,
                    0,
                    AppSpacing.s16,
                    AppSpacing.s20,
                  ),
                  sliver: PhotoUploadSection(
                    tripId: widget.tripId,
                    schedule: schedule,
                    associatedPhotos: associatedPhotos,
                    isViewer: isViewer,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWishlistVoteCard(
    AppColorsExtension colors,
    bool isDark,
    int yesVotes,
    int noVotes,
    List<ScheduleVote> votes,
    TripWorkspace workspace,
    ScheduleItem schedule,
  ) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '일정 찬반 투표',
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Gaps.h16,
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '찬성',
                      style: AppTextStyles.caption.copyWith(
                        color: colors.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Gaps.h4,
                    Text(
                      '$yesVotes 명',
                      style: AppTextStyles.titleLarge.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.success,
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 40, color: colors.border),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '반대',
                      style: AppTextStyles.caption.copyWith(
                        color: colors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Gaps.h4,
                    Text(
                      '$noVotes 명',
                      style: AppTextStyles.titleLarge.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.danger,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Divider(height: 28, thickness: 1, color: colors.border),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.successLight,
                    foregroundColor: colors.success,
                    elevation: 0,
                    padding: AppSpacing.v12,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppDecorations.borderMedium,
                    ),
                  ).withPressMark(context),
                  icon: const Icon(Icons.thumb_up_alt_rounded, size: 18),
                  label: Text(
                    '찬성',
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => _voteOnWishlist(schedule.id, true),
                ),
              ),
              Gaps.w12,
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.dangerLight,
                    foregroundColor: colors.danger,
                    elevation: 0,
                    padding: AppSpacing.v12,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppDecorations.borderMedium,
                    ),
                  ).withPressMark(context),
                  icon: const Icon(Icons.thumb_down_alt_rounded, size: 18),
                  label: Text(
                    '반대',
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => _voteOnWishlist(schedule.id, false),
                ),
              ),
            ],
          ),
          if (votes.isNotEmpty) ...[
            Divider(height: 20, thickness: 1, color: colors.border),
            Text(
              '참여 현황',
              style: AppTextStyles.caption.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
            Gaps.h10,
            ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: votes.length,
              itemBuilder: (context, idx) {
                final voteItem = votes[idx];
                final member = workspace.members.firstWhere(
                  (m) => m.id == voteItem.userId,
                  orElse:
                      () => TripMember(
                        id: voteItem.userId,
                        name: '멤버',
                        role: 'viewer',
                        status: 'accepted',
                      ),
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        member.name,
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        voteItem.vote ? '가고 싶음' : '보류',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: voteItem.vote ? colors.primary : colors.danger,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAssociatedPlaceCard(
    AppColorsExtension colors,
    Place associatedPlace,
    bool isViewer,
    TripWorkspace workspace,
    bool isWishlist,
  ) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '연동된 여행 장소',
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Gaps.h14,
          InkWell(
            onTap: () async {
              final query = Uri.encodeComponent(
                '${associatedPlace.name} ${associatedPlace.address}',
              );
              final url = Uri.parse(
                'https://www.google.com/maps/search/?api=1&query=$query',
              );
              if (await canLaunchUrl(url)) {
                await launchUrl(url, mode: LaunchMode.externalApplication);
              }
            },
            borderRadius: AppDecorations.borderLarge,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.1),
                      borderRadius: AppDecorations.borderLarge,
                    ),
                    child: Text(
                      _getCategoryIcon(associatedPlace.category),
                      style: AppTextStyles.titleMedium,
                    ),
                  ),
                  Gaps.w14,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          associatedPlace.name,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Gaps.h4,
                        Text(
                          associatedPlace.address,
                          style: AppTextStyles.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Gaps.w8,
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 16,
                    color: colors.textLight,
                  ),
                ],
              ),
            ),
          ),
          if (!isWishlist) ...[
            Gaps.h16,
            PlaceRatingsSection(
              place: associatedPlace,
              members: workspace.members,
              isViewer: isViewer,
              currentUserId: _currentUserId,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShareLinksCard(
    AppColorsExtension colors,
    bool isDark,
    ScheduleMeta meta,
    ScheduleItem schedule,
    bool isViewer,
  ) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '🔗 관련 공유 링크',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!isViewer)
                TouchTarget(
                  child: InkWell(
                    onTap:
                        () => AddLinkBottomSheet.show(
                          context: context,
                          schedule: schedule,
                          tripId: widget.tripId,
                        ),
                    borderRadius: AppDecorations.borderSmall,
                    child: Padding(
                      padding: AppSpacing.chip,
                      child: Text(
                        '+ 추가',
                        style: AppTextStyles.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Gaps.h14,
          if (meta.links.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              child: Center(
                child: Text(
                  '등록된 유튜브 또는 블로그 링크가 없어요.',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: meta.links.length,
              separatorBuilder:
                  (context, idx) => Divider(color: colors.border, height: 18),
              itemBuilder: (context, idx) {
                final link = meta.links[idx];
                final type = link['type'] as String? ?? 'youtube';
                final isYoutube = type == 'youtube';
                final url = link['url'] as String? ?? '';
                final comment = link['comment'] as String? ?? '';

                return Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isYoutube
                                ? (isDark
                                    ? colors.dangerLight
                                    : colors.dangerLight)
                                : (isDark
                                    ? colors.successLight
                                    : colors.successLight),
                        borderRadius: AppDecorations.borderSmall,
                      ),
                      child: Icon(
                        isYoutube
                            ? Icons.play_circle_fill_rounded
                            : Icons.article_rounded,
                        size: 14,
                        color:
                            isYoutube
                                ? (isDark
                                    ? colors.dangerLight
                                    : AppColors.danger)
                                : (isDark
                                    ? colors.successLight
                                    : AppColors.success),
                      ),
                    ),
                    Gaps.w10,
                    Expanded(
                      child: TouchTarget(
                        child: PressInk(
                          onTap: () async {
                            final uri = Uri.parse(url);
                            if (await canLaunchUrl(uri)) {
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          },
                          decoration: BoxDecoration(
                            borderRadius: AppDecorations.borderSmall,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                comment.isNotEmpty
                                    ? comment
                                    : (isYoutube ? '유튜브 비디오 보기' : '블로그 리뷰 보기'),
                                style: AppTextStyles.bodySmall.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Gaps.h2,
                              Text(
                                url,
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.textLight,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (!isViewer)
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          color: colors.textLight,
                          size: 18,
                        ),
                        onPressed: () => _removeLink(schedule, idx),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildAssociatedExpensesCard(
    AppColorsExtension colors,
    PublicExpenseTotals? totals,
    String scheduleId,
  ) {
    final associatedExpenses = totals?.rows(scheduleId) ?? const [];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '연동 경비 지출',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Gaps.h14,
          if (totals == null &&
              ref.watch(settlementProvider(widget.tripId)).isLoading)
            const LinearProgressIndicator(semanticsLabel: '일정 경비 조회 중')
          else if (totals == null)
            TextButton(
              onPressed:
                  () => ref
                      .read(
                        currentUserTripWorkspaceProvider(
                          widget.tripId,
                        ).notifier,
                      )
                      .refreshSections(expenseSection),
              child: const Text('일정 경비 미확정 · 다시 불러오기'),
            )
          else if (associatedExpenses.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              child: Center(
                child: Text(
                  '이 일정과 관련된 경비 지출이 없어요.',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            )
          else ...[
            ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: associatedExpenses.length,
              itemBuilder: (context, idx) {
                final row = associatedExpenses[idx];
                final exp = row.expense;
                final payer =
                    ref.read(expenseAccessProvider(widget.tripId))?.members[exp
                        .paidBy];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.s6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  exp.title,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Gaps.h2,
                                Text(
                                  '결제자: ${payer?.name ?? '멤버'}',
                                  style: AppTextStyles.caption.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Flexible(
                            child: Text(
                              totals.amount(row),
                              style: AppTextStyles.bodySmall.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Gaps.h4,
                      ExpenseBadges(expense: exp),
                    ],
                  ),
                );
              },
            ),
            Divider(height: 20, thickness: 1, color: colors.border),
            Wrap(
              spacing: AppSpacing.s8,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  '기준 통화 지출 합계',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
                Text(
                  totals.scheduleBase(scheduleId),
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.danger,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

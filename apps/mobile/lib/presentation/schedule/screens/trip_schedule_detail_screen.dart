import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/schedule/widgets/photo_upload_section.dart';
import 'package:moyeo/presentation/schedule/widgets/place_ratings_section.dart';

// Extracted sheet & widgets imports
import 'package:moyeo/presentation/schedule/widgets/add_link_bottom_sheet.dart';
import 'package:moyeo/presentation/schedule/widgets/detail_sliver_header.dart';
import 'package:moyeo/presentation/schedule/widgets/detail_schedule_info_card.dart';
import 'package:moyeo/presentation/schedule/widgets/detail_bottom_action_bar.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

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

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref
            .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
            .loadWorkspace(widget.tripId, includePhotos: true);
      }
    });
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
    final meta = parseScheduleMeta(item.description);
    final newLinks = List<Map<String, dynamic>>.from(meta.links);
    if (index < 0 || index >= newLinks.length) return;
    newLinks.removeAt(index);

    final newPacked = jsonEncode({'memo': meta.memo, 'links': newLinks});

    final tripRepo = sl<TripRepository>();
    final result = await tripRepo.updateSchedule(
      id: item.id,
      description: newPacked,
    );

    result.when(
      success: (_) async {
        await ref
            .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
            .loadWorkspace(widget.tripId);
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
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
            body: Center(child: Text(msg)),
          ),
      success: (workspace) {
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
          return Scaffold(
            backgroundColor: colors.background,
            body: const Center(child: Text('일정을 찾을 수 없거나 삭제되었습니다.')),
          );
        }

        final isWishlist = schedule.status == 'wishlist';
        final associatedPlace =
            schedule.placeId != null
                ? workspace.places
                    .where((p) => p.id == schedule.placeId)
                    .firstOrNull
                : null;
        final associatedExpenses =
            workspace.expenses
                .where((e) => e.scheduleId == schedule.id)
                .toList();
        final totalExpenseAmount = associatedExpenses.fold<double>(
          0.0,
          (sum, e) => sum + e.amountBase,
        );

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
        if (firstSchedulePhoto != null) {
          resolvedHeroImageUrl =
              firstSchedulePhoto.displayUrl.isNotEmpty
                  ? firstSchedulePhoto.displayUrl
                  : firstSchedulePhoto.thumbnailUrl;
        } else {
          String rawCover = '';
          final scheduleDesc = schedule.description;
          if (scheduleDesc.startsWith('{') && scheduleDesc.endsWith('}')) {
            try {
              final parsed = jsonDecode(scheduleDesc);
              final memoStr = parsed['memo'] as String? ?? '';
              final match = RegExp(
                r'^\[coverImage:\s*([^\]]+)\]',
              ).firstMatch(memoStr);
              if (match != null) rawCover = match.group(1) ?? '';
            } catch (_) {}
          } else {
            final match = RegExp(
              r'^\[coverImage:\s*([^\]]+)\]',
            ).firstMatch(scheduleDesc);
            if (match != null) rawCover = match.group(1) ?? '';
          }

          if (rawCover.isEmpty && associatedPlace != null) {
            rawCover = _getPlaceCoverPath(associatedPlace);
          }

          if (rawCover.isNotEmpty) {
            if (rawCover.startsWith('/')) {
              final pathOnly = rawCover.replaceFirst(
                '/api/places/photo?name=',
                '',
              );
              resolvedHeroImageUrl = Config.googlePlacesPhotoUrlFromEncodedName(
                pathOnly,
              );
            } else {
              resolvedHeroImageUrl = toPublicStorageUrl(rawCover);
            }
          } else if (associatedPlace != null) {
            resolvedHeroImageUrl = Config.googlePlacesPhotoUrl(
              associatedPlace.name,
            );
          }
        }

        final userAccess = resolveTripMemberAccess(workspace, _currentUserId);
        final userMember = userAccess.member;
        final isViewer = userMember.role == 'viewer';
        final bool canEditOrDelete =
            userMember.role == 'owner' || schedule.createdBy == _currentUserId;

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
                canEditOrDelete: canEditOrDelete,
                isViewer: isViewer,
                associatedPlace: associatedPlace,
              ),
              SliverList(
                delegate: SliverChildListDelegate([
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 20.0,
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
                            associatedExpenses,
                            workspace,
                            totalExpenseAmount,
                          ),
                          Gaps.h16,
                        ],
                        PhotoUploadSection(
                          tripId: widget.tripId,
                          schedule: schedule,
                          associatedPhotos: associatedPhotos,
                          isViewer: isViewer,
                        ),
                      ],
                    ),
                  ),
                ]),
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
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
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
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Gaps.h4,
                    Text(
                      '$yesVotes 명',
                      style: TextStyle(
                        fontSize: 22,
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
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Gaps.h4,
                    Text(
                      '$noVotes 명',
                      style: TextStyle(
                        fontSize: 22,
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
                  ),
                  icon: const Icon(Icons.thumb_up_alt_rounded, size: 18),
                  label: const Text(
                    '찬성',
                    style: TextStyle(fontWeight: FontWeight.w600),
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
                  ),
                  icon: const Icon(Icons.thumb_down_alt_rounded, size: 18),
                  label: const Text(
                    '반대',
                    style: TextStyle(fontWeight: FontWeight.w600),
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
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
            Gaps.h10,
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: votes.length,
              itemBuilder: (context, idx) {
                final voteItem = votes[idx];
                final member = workspace.members.firstWhere(
                  (m) => m.id == voteItem.userId,
                  orElse:
                      () => TripMember(
                        id: voteItem.userId,
                        name: '동행자',
                        role: 'viewer',
                        status: 'accepted',
                      ),
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        member.name,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        voteItem.vote ? '가고싶음' : '보류',
                        style: TextStyle(
                          fontSize: 13,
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
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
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
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4.0),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _getCategoryIcon(associatedPlace.category),
                      style: const TextStyle(fontSize: 22),
                    ),
                  ),
                  Gaps.w14,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          associatedPlace.name,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        Gaps.h4,
                        Text(
                          associatedPlace.address,
                          style: TextStyle(
                            fontSize: 12,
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
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              if (!isViewer)
                InkWell(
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
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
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
                  '등록된 유튜브 또는 블로그 링크가 없습니다.',
                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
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
                      padding: EdgeInsets.symmetric(
                        horizontal: AppSpacing.s8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isYoutube
                                ? (isDark
                                    ? const Color(0xFF2D1A1A)
                                    : Colors.red.shade50)
                                : (isDark
                                    ? const Color(0xFF1A2D22)
                                    : Colors.green.shade50),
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
                                    ? Colors.redAccent.shade100
                                    : Colors.red.shade700)
                                : (isDark
                                    ? Colors.green.shade300
                                    : Colors.green.shade700),
                      ),
                    ),
                    Gaps.w10,
                    Expanded(
                      child: GestureDetector(
                        onTap: () async {
                          final uri = Uri.parse(url);
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          }
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              comment.isNotEmpty
                                  ? comment
                                  : (isYoutube ? '유튜브 비디오 보기' : '블로그 리뷰 보기'),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            Gaps.h2,
                            Text(
                              url,
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.textLight,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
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
    List<Expense> associatedExpenses,
    TripWorkspace workspace,
    double totalExpenseAmount,
  ) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '연동 경비 지출',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
          Gaps.h14,
          if (associatedExpenses.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              child: Center(
                child: Text(
                  '이 일정과 관련된 경비 지출이 없습니다.',
                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                ),
              ),
            )
          else ...[
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: associatedExpenses.length,
              itemBuilder: (context, idx) {
                final exp = associatedExpenses[idx];
                final payer = workspace.members.firstWhere(
                  (m) => m.id == exp.paidBy,
                  orElse:
                      () => TripMember(
                        id: exp.paidBy,
                        name: '동행자',
                        role: 'viewer',
                        status: 'accepted',
                      ),
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              exp.title,
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Gaps.h2,
                            Text(
                              '결제자: ${payer.name}',
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${currencySymbol(exp.currency)} ${exp.totalAmount.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            Divider(height: 20, thickness: 1, color: colors.border),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '원화 정산 기준 총합',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
                Text(
                  '총 ${totalExpenseAmount.toStringAsFixed(0)} ${workspace.trip.baseCurrency}',
                  style: TextStyle(
                    fontSize: 15,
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

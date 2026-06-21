import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../../../core/config.dart';
import '../../../../core/constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/storage_url.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class WishlistItemCard extends StatelessWidget {
  final ScheduleItem schedule;
  final TripWorkspace workspace;
  final String? currentUserId;
  final bool isViewer;
  final Future<void> Function(String scheduleId, bool vote) onVote;
  final Future<void> Function(String scheduleId) onDelete;
  final VoidCallback onTap;

  const WishlistItemCard({
    super.key,
    required this.schedule,
    required this.workspace,
    required this.currentUserId,
    required this.isViewer,
    required this.onVote,
    required this.onDelete,
    required this.onTap,
  });

  String _getMemberName(String userId) {
    final member =
        workspace.members.where((m) => m.id == userId).firstOrNull;
    return member?.name ?? '알 수 없는 멤버';
  }

  Widget _buildPlaceIconPlaceholder(String? category) {
    IconData iconData = Icons.place_outlined;
    if (category != null) {
      switch (category) {
        case 'restaurant':
          iconData = Icons.restaurant_outlined;
          break;
        case 'cafe':
          iconData = Icons.local_cafe_outlined;
          break;
        case 'accommodation':
          iconData = Icons.hotel_outlined;
          break;
        case 'landmark':
          iconData = Icons.landscape_outlined;
          break;
        case 'shopping':
          iconData = Icons.shopping_bag_outlined;
          break;
        case 'airport':
          iconData = Icons.local_airport_outlined;
          break;
        case 'transport':
          iconData = Icons.directions_bus_outlined;
          break;
        case 'etc':
        default:
          iconData = Icons.place_outlined;
          break;
      }
    }
    return Center(child: Icon(iconData, color: AppColors.textLight, size: 24));
  }

  Widget _buildVotersAvatars(List<ScheduleVote> votes, List<TripMember> members) {
    final votedMembers = votes
        .map((v) => members.where((m) => m.id == v.userId).firstOrNull)
        .whereType<TripMember>()
        .toList();

    if (votedMembers.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 20,
      width: (votedMembers.length > 3 ? 4 : votedMembers.length) * 12.0 + 8.0,
      child: Stack(
        children: [
          ...List.generate(
            votedMembers.length > 3 ? 3 : votedMembers.length,
            (index) {
              final member = votedMembers[index];
              final avatarUrl = member.avatarUrl;
              return Positioned(
                left: index * 12.0,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: CircleAvatar(
                    radius: 9,
                    backgroundColor: Colors.grey.shade200,
                    backgroundImage: avatarUrl != null && avatarUrl.isNotEmpty
                        ? CachedNetworkImageProvider(toPublicStorageUrl(avatarUrl))
                        : null,
                    child: avatarUrl == null || avatarUrl.isEmpty
                        ? Text(
                            member.name.isNotEmpty ? member.name[0] : '?',
                            style: const TextStyle(fontSize: 8, fontWeight: FontWeight.bold),
                          )
                        : null,
                  ),
                ),
              );
            },
          ),
          if (votedMembers.length > 3)
            Positioned(
              left: 3 * 12.0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '+${votedMembers.length - 3}',
                  style: const TextStyle(fontSize: 8, fontWeight: FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final linkedPlace = schedule.placeId != null
        ? workspace.places
            .where((p) => p.id == schedule.placeId)
            .firstOrNull
        : null;

    final displayMemo = parseScheduleMeta(schedule.description).memo;

    final scheduleVotes = workspace.scheduleVotes
        .where((v) => v.scheduleId == schedule.id)
        .toList();
    final yesVotes = scheduleVotes.where((v) => v.vote).length;
    final noVotes = scheduleVotes.where((v) => !v.vote).length;
    final myVote = scheduleVotes
        .where((v) => v.userId == currentUserId)
        .firstOrNull
        ?.vote;

    final schedulePhotos = workspace.photos.where(
      (p) => p.scheduleId == schedule.id,
    );
    final firstPhoto = schedulePhotos.isEmpty ? null : schedulePhotos.first;

    String? placeImageUrl;
    if (firstPhoto != null) {
      placeImageUrl = firstPhoto.thumbnailUrl.isNotEmpty
          ? firstPhoto.thumbnailUrl
          : firstPhoto.displayUrl;
    } else if (linkedPlace != null) {
      final memo = linkedPlace.memo;
      String rawCover = '';
      if (memo.startsWith('[coverImage:')) {
        final match = RegExp(
          r'^\[coverImage:\s*([^\]]+)\]',
        ).firstMatch(memo);
        if (match != null) {
          rawCover = match.group(1) ?? '';
        }
      }

      if (rawCover.isNotEmpty) {
        if (rawCover.startsWith('/')) {
          final pathOnly = rawCover.replaceFirst(
            '/api/places/photo?name=',
            '',
          );
          placeImageUrl = Config.googlePlacesPhotoUrlFromEncodedName(
            pathOnly,
          );
        } else {
          placeImageUrl = toPublicStorageUrl(rawCover);
        }
      } else {
        placeImageUrl = Config.googlePlacesPhotoUrl(linkedPlace.name);
      }
    }

    final isOwner = workspace.members.any((m) => m.id == currentUserId && m.role == 'owner');
    final canDelete = !isViewer && (schedule.createdBy == currentUserId || isOwner);

    return GestureDetector(
      onTap: onTap,
      child: Card(
        elevation: 0,
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.grey.shade100),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. 좌측 썸네일 이미지 영역
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 70,
                  height: 70,
                  color: AppColors.background,
                  child: placeImageUrl != null
                      ? CachedNetworkImage(
                          imageUrl: placeImageUrl,
                          fit: BoxFit.cover,
                          placeholder: (context, url) =>
                              Container(color: AppColors.background),
                          errorWidget: (context, url, error) =>
                              _buildPlaceIconPlaceholder(
                            linkedPlace?.category,
                          ),
                        )
                      : _buildPlaceIconPlaceholder(
                          linkedPlace?.category,
                        ),
                ),
              ),
              const SizedBox(width: 12),

              // 2. 우측 텍스트 및 상세 영역
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (linkedPlace != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              PlaceCategory.values
                                  .firstWhere(
                                    (c) => c.name == linkedPlace.category,
                                    orElse: () => PlaceCategory.etc,
                                  )
                                  .label,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        const SizedBox(width: 8),
                        Text(
                          '추가: ${_getMemberName(schedule.createdBy)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textLight,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      schedule.title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (displayMemo.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        displayMemo,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),

              // 3. 투표 영역 및 삭제
              Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _WishlistVoteChip(
                        count: yesVotes,
                        icon: Icons.thumb_up_alt_rounded,
                        isSelected: myVote == true,
                        selectedColor: AppColors.primary,
                        onTap: () => onVote(schedule.id, true),
                      ),
                      const SizedBox(width: 6),
                      _WishlistVoteChip(
                        count: noVotes,
                        icon: Icons.thumb_down_alt_rounded,
                        isSelected: myVote == false,
                        selectedColor: const Color(0xFFEF4444),
                        onTap: () => onVote(schedule.id, false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildVotersAvatars(scheduleVotes, workspace.members),
                      const SizedBox(width: 4),
                      Text(
                        '참여 ${scheduleVotes.length}명',
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.textLight,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (canDelete) ...[
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: () => onDelete(schedule.id),
                      child: const Icon(
                        Icons.delete_outline,
                        color: Colors.grey,
                        size: 18,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WishlistVoteChip extends StatelessWidget {
  final int count;
  final IconData icon;
  final bool isSelected;
  final Color selectedColor;
  final VoidCallback onTap;

  const _WishlistVoteChip({
    required this.count,
    required this.icon,
    required this.isSelected,
    required this.selectedColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = isSelected ? selectedColor : AppColors.textSecondary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? selectedColor.withAlpha(22) : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? selectedColor : Colors.grey.shade200,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

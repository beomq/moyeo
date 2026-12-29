import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar_stack.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_cover_cache.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_skeleton.dart';

import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';

class MainTripCard extends ConsumerStatefulWidget {
  final Trip trip;
  final DateTime todayMidnight;

  const MainTripCard({
    super.key,
    required this.trip,
    required this.todayMidnight,
  });

  @override
  ConsumerState<MainTripCard> createState() => _MainTripCardState();
}

class _MainTripCardState extends ConsumerState<MainTripCard> {
  Result<List<TripMember>, Exception>? _people;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _loadMainTripMembers();
  }

  @override
  void didUpdateWidget(covariant MainTripCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.id != widget.trip.id) {
      _loadMainTripMembers();
    }
  }

  void _loadMainTripMembers() async {
    final request = ++_request;
    _people = null;
    final result = await ref
        .read(tripListViewModelProvider.notifier)
        .loadTripMembers(widget.trip.id);
    if (!mounted || request != _request) return;
    setState(() => _people = result);
  }

  String _getMemberLabel(List<TripMember> members) {
    if (members.isEmpty) return '함께 가는 사람 없음';
    if (members.length == 1) return '${members.first.name} 님';
    return '${members.first.name} 님 외 ${members.length - 1}명';
  }

  Widget _buildAvatarStack(List<TripMember> members) {
    if (members.isEmpty) return const SizedBox.shrink();
    final colors = AppColors.of(context);

    return AppAvatarStack(
      items:
          members
              .map(
                (member) => AppAvatarItem(
                  avatarUrl: member.avatarUrl,
                  name: member.name,
                ),
              )
              .toList(),
      radius: 13,
      overlap: 12,
      badgeSize: 26,
      borderWidth: AppBorders.widthRegular,
      borderColor: colors.background,
      badgeBackgroundColor: colors.textSecondary,
      badgeTextColor: colors.background,
    );
  }

  @override
  Widget build(BuildContext context) {
    final members = _people?.whenOrNull(success: (value) => value);
    String? imageUrl;
    try {
      if (widget.trip.description.startsWith('{')) {
        final parsed = jsonDecode(widget.trip.description);
        if (parsed is Map && parsed.containsKey('coverImageUrl')) {
          imageUrl = parsed['coverImageUrl'] as String?;
        }
      }
    } catch (_) {}

    final start =
        DateTime.tryParse(widget.trip.startDate) ?? widget.todayMidnight;
    final end = DateTime.tryParse(widget.trip.endDate) ?? widget.todayMidnight;

    bool isLive = false;
    String dDayText = '';
    if ((widget.todayMidnight.isAfter(start) ||
            widget.todayMidnight.isAtSameMomentAs(start)) &&
        (widget.todayMidnight.isBefore(end) ||
            widget.todayMidnight.isAtSameMomentAs(end))) {
      isLive = true;
      dDayText = '여행 중';
    } else {
      final diff = start.difference(widget.todayMidnight).inDays;
      dDayText = 'D-$diff';
    }

    final formattedStart = widget.trip.startDate.replaceAll('-', '.');
    final formattedEnd = widget.trip.endDate.replaceAll('-', '.');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return AppCard(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s24,
        vertical: AppSpacing.s4,
      ),
      padding: EdgeInsets.zero,
      onTap: () => context.go('/trips/${widget.trip.id}'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppCard.defaultRadius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                Container(
                  height: 220,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        colors.primary,
                        colors.primary.withValues(alpha: 0.7),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child:
                      imageUrl != null && imageUrl.isNotEmpty
                          ? TripCoverImage(
                            tripId: widget.trip.id,
                            imageUrl: imageUrl,
                            width: double.infinity,
                            height: 220,
                            fit: BoxFit.cover,
                            errorWidget: const Center(
                              child: Icon(
                                Icons.flight_takeoff,
                                size: 48,
                                color: Colors.white,
                              ),
                            ),
                          )
                          : const Center(
                            child: Icon(
                              Icons.flight_takeoff,
                              size: 48,
                              color: Colors.white,
                            ),
                          ),
                ),
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.75),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  left: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: isLive ? AppColors.live : AppColors.upcoming,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: (isLive ? AppColors.live : AppColors.upcoming)
                              .withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Text(
                      dDayText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 20,
                  left: 20,
                  right: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$formattedStart — $formattedEnd',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Gaps.h4,
                      Text(
                        widget.trip.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical: AppSpacing.s14,
              ),
              child: Row(
                children: [
                  if (members != null && members.isNotEmpty)
                    _buildAvatarStack(members)
                  else
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color:
                            isDark ? const Color(0xFF1E1E24) : Colors.grey[200],
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.person,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  Gaps.w10,
                  Expanded(
                    child: Text(
                      _people?.when(
                        success: _getMemberLabel,
                        failure: (_) => '함께 가는 사람을 불러오지 못했어요.',
                      ) ?? '함께 가는 사람을 불러오는 중이에요',
                      maxLines: members == null ? null : 1,
                      overflow: members == null ? TextOverflow.clip : TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Gaps.w8,
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.border),
                    ),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      color: colors.textSecondary,
                      size: 16,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MainTripCardSkeleton extends StatelessWidget {
  const MainTripCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s24,
        vertical: AppSpacing.s4,
      ),
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppCard.defaultRadius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSkeleton(width: double.infinity, height: 220, borderRadius: 0),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical: AppSpacing.s14,
              ),
              child: Row(
                children: [
                  AppSkeleton(width: 26, height: 26, borderRadius: 13),
                  Gaps.w10,
                  Expanded(
                    child: AppSkeleton(
                      width: double.infinity,
                      height: 14,
                      borderRadius: 6,
                    ),
                  ),
                  Gaps.w8,
                  AppSkeleton(width: 28, height: 28, borderRadius: 14),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/util/avatar_helper.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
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
  List<TripMember>? _mainTripMembers;
  String? _loadedTripId;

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
    final tripId = widget.trip.id;
    if (_loadedTripId == tripId) return;
    _loadedTripId = tripId;

    final result = await ref
        .read(tripListViewModelProvider.notifier)
        .loadTripMembers(tripId);

    result.when(
      success: (members) {
        if (mounted) {
          setState(() {
            _mainTripMembers = members;
          });
        }
      },
      failure: (_) {
        if (mounted) {
          setState(() {
            _loadedTripId = null;
          });
        }
      },
    );
  }

  String _getEnglishTitle(String title) {
    if (title.contains('가고시마')) return 'Kagoshima';
    if (title.contains('도쿄')) return 'Tokyo';
    if (title.contains('제주')) return 'Jeju';
    if (title.contains('서울')) return 'Seoul';
    if (title.contains('오사카')) return 'Osaka';
    if (title.contains('후쿠오카')) return 'Fukuoka';
    return '';
  }

  String _getMemberLabel(List<TripMember> members) {
    if (members.isEmpty) return '동행자 없음';
    if (members.length == 1) return '${members.first.name} 님 동행 중';
    return '${members.first.name} 님 외 ${members.length - 1}명 동행 중';
  }

  Widget _buildAvatarStack(List<TripMember> members) {
    if (members.isEmpty) return const SizedBox.shrink();
    final colors = AppColors.of(context);

    final displayMembers = members.take(3).toList();
    final remainingCount = members.length - 3;

    return SizedBox(
      height: 28,
      width: (displayMembers.length * 18.0) + (remainingCount > 0 ? 24.0 : 0.0),
      child: Stack(
        children: [
          ...List.generate(displayMembers.length, (index) {
            final member = displayMembers[index];
            final initials =
                member.name.isNotEmpty
                    ? member.name.substring(0, 1).toUpperCase()
                    : 'U';

            return Positioned(
              left: index * 16.0,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: colors.background,
                    width: AppBorders.widthRegular,
                  ),
                  color: Colors.grey[300],
                ),
                child: ClipOval(
                  child:
                      member.avatarUrl != null && member.avatarUrl!.isNotEmpty
                          ? Image.network(
                            getAvatarUrl(member.avatarUrl),
                            fit: BoxFit.cover,
                          )
                          : Center(
                            child: Text(
                              initials,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                ),
              ),
            );
          }),
          if (remainingCount > 0)
            Positioned(
              left: displayMembers.length * 16.0,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.grey[200],
                  border: Border.all(
                    color: colors.background,
                    width: AppBorders.widthRegular,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  '+$remainingCount',
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String? imageUrl;
    try {
      if (widget.trip.description.startsWith('{')) {
        final parsed = jsonDecode(widget.trip.description);
        if (parsed is Map && parsed.containsKey('coverImageUrl')) {
          imageUrl = toPublicStorageUrl(parsed['coverImageUrl'] as String?);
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
      dDayText = 'LIVE NOW';
    } else {
      final diff = start.difference(widget.todayMidnight).inDays;
      dDayText = 'D-$diff';
    }

    final formattedStart = widget.trip.startDate.replaceAll('-', '.');
    final formattedEnd = widget.trip.endDate.replaceAll('-', '.');
    final engTitle = _getEnglishTitle(widget.trip.title);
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
                          ? Image.network(
                            imageUrl,
                            width: double.infinity,
                            height: 220,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return const Center(
                                child: Icon(
                                  Icons.flight_takeoff,
                                  size: 48,
                                  color: Colors.white,
                                ),
                              );
                            },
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
                        fontSize: 10,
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
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            widget.trip.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.5,
                            ),
                          ),
                          if (engTitle.isNotEmpty) ...[
                            Gaps.w8,
                            Text(
                              engTitle,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                                fontStyle: FontStyle.italic,
                                fontFamily: 'serif',
                              ),
                            ),
                          ],
                        ],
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
                  if (_mainTripMembers != null && _mainTripMembers!.isNotEmpty)
                    _buildAvatarStack(_mainTripMembers!)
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
                      _mainTripMembers != null
                          ? _getMemberLabel(_mainTripMembers!)
                          : '동행자 정보를 불러오는 중...',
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

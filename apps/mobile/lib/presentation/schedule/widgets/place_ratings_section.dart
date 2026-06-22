import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/viewmodels/place_ratings_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';

class PlaceRatingsSection extends ConsumerWidget {
  final Place place;
  final List<TripMember> members;
  final bool isViewer;
  final String? currentUserId;

  const PlaceRatingsSection({
    super.key,
    required this.place,
    required this.members,
    required this.isViewer,
    required this.currentUserId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratingsAsync = ref.watch(placeRatingsViewModelProvider(place.id));
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ratingsAsync.when(
      loading:
          () => const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.s20),
            child: Center(child: CircularProgressIndicator()),
          ),
      error:
          (err, stack) => Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.s10),
            child: Text(
              '평점을 불러오는 중 오류가 발생했습니다: $err',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ),
      data: (ratings) {
        final ratingsCount = ratings.length;
        double sum = 0;
        int myRating = 0;

        for (final r in ratings) {
          sum += r.rating;
          if (r.userId == currentUserId) {
            myRating = r.rating;
          }
        }
        final averageRating = ratingsCount > 0 ? sum / ratingsCount : 0.0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: AppSpacing.all16,
              decoration: BoxDecoration(
                color: isDark ? AppCard.darkElevatedSurface : colors.background,
                borderRadius: AppDecorations.borderLarge,
              ),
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
                              '장소 평점 매기기',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              ratingsCount > 0
                                  ? '평균 ${averageRating.toStringAsFixed(1)} · $ratingsCount명 참여'
                                  : '아직 평가가 없습니다',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                            if (myRating > 0) ...[
                              Gaps.h2,
                              Text(
                                '내 평점 $myRating점 · 같은 별을 다시 누르면 취소',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.primary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!isViewer)
                        Row(
                          children: List.generate(5, (index) {
                            final starIndex = index + 1;
                            final isFilled = starIndex <= myRating;
                            return GestureDetector(
                              onTap: () async {
                                final notifier = ref.read(
                                  placeRatingsViewModelProvider(
                                    place.id,
                                  ).notifier,
                                );
                                if (myRating == starIndex) {
                                  // 삭제
                                  final result = await notifier.deleteRating();
                                  result.when(
                                    success: (_) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text('평점을 취소했습니다.'),
                                        ),
                                      );
                                    },
                                    failure: (error) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text('평점 취소 실패: $error'),
                                        ),
                                      );
                                    },
                                  );
                                } else {
                                  // 등록/수정
                                  final result = await notifier.upsertRating(
                                    starIndex,
                                  );
                                  result.when(
                                    success: (_) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            '장소에 평점 $starIndex점을 매겼습니다!',
                                          ),
                                        ),
                                      );
                                    },
                                    failure: (error) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text('평점 저장 실패: $error'),
                                        ),
                                      );
                                    },
                                  );
                                }
                              },
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 1),
                                child: Icon(
                                  isFilled
                                      ? Icons.star_rounded
                                      : Icons.star_border_rounded,
                                  color:
                                      isFilled
                                          ? AppColors.warning
                                          : colors.textLight,
                                  size: 26,
                                ),
                              ),
                            );
                          }),
                        ),
                    ],
                  ),
                  if (ratings.isNotEmpty) ...[
                    Divider(height: 24, thickness: 1, color: colors.border),
                    Text(
                      '동행자 평가 피드백',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                    Gaps.h10,
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: ratings.length,
                      separatorBuilder: (context, idx) => Gaps.h10,
                      itemBuilder: (context, idx) {
                        final ratingItem = ratings[idx];
                        final name = ratingItem.name;
                        final stars = ratingItem.rating;
                        final avatarUrl = ratingItem.avatarUrl;

                        final member = members.firstWhere(
                          (m) => m.id == ratingItem.userId,
                          orElse:
                              () => TripMember(
                                id: ratingItem.userId,
                                name: name,
                                role: 'viewer',
                                status: 'accepted',
                              ),
                        );
                        final rawAvatar =
                            avatarUrl.isNotEmpty
                                ? avatarUrl
                                : (member.avatarUrl ?? '');
                        final finalAvatar = toPublicStorageUrl(
                          rawAvatar.isNotEmpty ? rawAvatar : null,
                        );

                        return Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 12,
                                  backgroundColor: colors.primary.withValues(
                                    alpha: 0.1,
                                  ),
                                  backgroundImage:
                                      finalAvatar.isNotEmpty
                                          ? CachedNetworkImageProvider(
                                            finalAvatar,
                                          )
                                          : null,
                                  child:
                                      finalAvatar.isEmpty
                                          ? Text(
                                            name.isNotEmpty
                                                ? name
                                                    .substring(0, 1)
                                                    .toUpperCase()
                                                : 'U',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: colors.primary,
                                            ),
                                          )
                                          : null,
                                ),
                                Gaps.w8,
                                Text(
                                  name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: List.generate(
                                5,
                                (starIdx) => Icon(
                                  starIdx < stars
                                      ? Icons.star_rounded
                                      : Icons.star_border_rounded,
                                  color:
                                      starIdx < stars
                                          ? AppColors.warning
                                          : colors.textLight,
                                  size: 14,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            Gaps.h16,
          ],
        );
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/viewmodels/place_ratings_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_text_extent.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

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

  static const _title = '장소 평점 매기기';
  static final _titleStyle = AppTextStyles.bodySmall.copyWith(
    fontWeight: FontWeight.w600,
  );
  static const _inset = AppSpacing.s16;
  static const _starSize = 26.0;

  /// 별 그림이 글과 같은 세로줄에 서도록 누르는 칸의 남는 폭만큼 뺀 여백.
  static const _starInset =
      _inset - (AppIconButton.minTouchTarget - _starSize) / 2;

  /// 제목 한 줄과 별 다섯이 나란히 들어가지 않으면 별을 제목 아래에 둔다.
  Widget _buildHeader(Widget summary, Widget stars) {
    const summaryPadding = EdgeInsets.symmetric(horizontal: _inset);
    if (isViewer) {
      return Padding(
        padding: summaryPadding,
        child: Row(children: [Expanded(child: summary)]),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final needed =
            _inset +
            textExtent(context, _title, _titleStyle).width +
            AppIconButton.minTouchTarget * 5 +
            _starInset;
        if (needed <= constraints.maxWidth) {
          return Padding(
            padding: const EdgeInsets.only(left: _inset, right: _starInset),
            child: Row(children: [Expanded(child: summary), stars]),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: summaryPadding, child: summary),
            Padding(
              padding: const EdgeInsets.only(left: _starInset),
              child: stars,
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratingsAsync = ref.watch(placeRatingsViewModelProvider(place.id));
    final colors = AppColors.of(context);

    return ratingsAsync.when(
      loading:
          () => const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.s20),
            child: Center(child: CircularProgressIndicator()),
          ),
      error:
          (_, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s10),
            child: Text(
              '평점을 불러오지 못했어요.',
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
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

        final summary = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_title, style: _titleStyle),
            const SizedBox(height: 3),
            Text(
              ratingsCount > 0
                  ? '평균 ${averageRating.toStringAsFixed(1)} · $ratingsCount명 참여'
                  : '아직 평가가 없습니다',
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
            if (myRating > 0) ...[
              Gaps.h2,
              Text(
                '내 평점 $myRating점 · 같은 별을 다시 누르면 취소',
                style: AppTextStyles.caption.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        );
        final starRow = Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(5, (index) {
            final starIndex = index + 1;
            final isFilled = starIndex <= myRating;
            return PressInk(
              onTap: () async {
                final notifier = ref.read(
                  placeRatingsViewModelProvider(place.id).notifier,
                );
                if (myRating == starIndex) {
                  // 삭제
                  final result = await notifier.deleteRating();
                  result.when(
                    success: (_) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('평점을 취소했습니다.')),
                      );
                    },
                    failure: (_) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('평점을 취소하지 못했어요. 잠시 후 다시 시도해 주세요.'),
                        ),
                      );
                    },
                  );
                } else {
                  // 등록/수정
                  final result = await notifier.upsertRating(starIndex);
                  result.when(
                    success: (_) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('장소에 평점 $starIndex점을 매겼습니다!')),
                      );
                    },
                    failure: (_) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('평점을 저장하지 못했어요. 잠시 후 다시 시도해 주세요.'),
                        ),
                      );
                    },
                  );
                }
              },
              decoration: const BoxDecoration(shape: BoxShape.circle),
              child: SizedBox.square(
                dimension: AppIconButton.minTouchTarget,
                child: Center(
                  child: Icon(
                    isFilled ? Icons.star_rounded : Icons.star_border_rounded,
                    color: isFilled ? AppColors.warning : colors.textLight,
                    size: _starSize,
                  ),
                ),
              ),
            );
          }),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(vertical: _inset),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: AppDecorations.borderLarge,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(summary, starRow),
                  if (ratings.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: _inset),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Divider(
                            height: 24,
                            thickness: 1,
                            color: colors.border,
                          ),
                          Text(
                            '동행자 평가 피드백',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w600,
                              color: colors.textSecondary,
                            ),
                          ),
                          Gaps.h10,
                          ListView.separated(
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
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
                              final finalAvatar = pictureRef(
                                rawAvatar.isNotEmpty ? rawAvatar : null,
                              );

                              return Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 12,
                                        backgroundColor: colors.primary
                                            .withValues(alpha: 0.1),
                                        backgroundImage:
                                            finalAvatar.isNotEmpty
                                                ? AppNetworkImage.circleAvatarProvider(
                                                  imageUrl: finalAvatar,
                                                  radius: 12,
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
                                                  style: AppTextStyles.caption
                                                      .copyWith(
                                                        fontSize: 11,
                                                        color: colors.primary,
                                                      ),
                                                )
                                                : null,
                                      ),
                                      Gaps.w8,
                                      Text(
                                        name,
                                        style: AppTextStyles.bodySmall.copyWith(
                                          fontWeight: FontWeight.w600,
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
                      ),
                    ),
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

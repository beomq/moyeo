import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/photos/viewmodels/trip_days.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart'
    show weekdayKo;

/// `1일 차  12월 27일 일요일`. 홈과 사진 탭이 하루를 같은 말로 부른다.
class TripDayTitle extends StatelessWidget {
  const TripDayTitle(this.day, {super.key});

  final TripDay day;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      header: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: AppSpacing.s8,
        children: [
          Text(
            '${day.number}일 차',
            style: AppTextStyles.titleLarge.copyWith(
              fontSize: 20,
              color: colors.textPrimary,
            ),
          ),
          Text(
            '${day.date.month}월 ${day.date.day}일 ${weekdayKo(day.date)}요일',
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.textSecondary,
              height: 1.7,
            ),
          ),
        ],
      ),
    );
  }
}

// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';

class TripCard extends StatelessWidget {
  final Trip trip;
  final VoidCallback onTap;

  TripCard({super.key, required this.trip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.s12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(trip.title, style: AppTextStyles.titleMedium),
          Gaps.h10,
          Row(
            children: [
              Icon(
                Icons.calendar_today_outlined,
                size: 14,
                color: colors.textSecondary,
              ),
              Gaps.w6,
              Text(
                '${trip.startDate} ~ ${trip.endDate}',
                style: AppTextStyles.bodySmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

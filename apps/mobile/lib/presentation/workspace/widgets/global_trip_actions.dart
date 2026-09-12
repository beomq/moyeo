import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';

class GlobalTripActions extends StatelessWidget {
  const GlobalTripActions({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context) {
    final path = '/trips/${Uri.encodeComponent(tripId)}';
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s24,
        vertical: AppSpacing.s8,
      ),
      child: Wrap(
        spacing: AppSpacing.s8,
        runSpacing: AppSpacing.s4,
        children: [
          AppChip(
            key: const ValueKey('trip-route-action'),
            label: '경유지',
            icon: Icons.route,
            onTap: () => context.push('$path/route'),
          ),
          AppChip(
            key: const ValueKey('trip-attendance-action'),
            label: '내 참석',
            icon: Icons.how_to_reg_outlined,
            onTap: () => context.push('$path/attendance'),
          ),
          AppChip(
            key: const ValueKey('trip-visit-import-action'),
            label: '방문 가져오기',
            icon: Icons.add_location_alt_outlined,
            onTap: () => context.push('$path/visits/import'),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_screen.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';

/// Compatibility adapter for existing trip-list call sites.
///
/// The surrounding `showDialog` still owns cancellation. Successful global
/// creation refreshes the list and preserves the previous workspace navigation.
class AddTripDialog extends ConsumerWidget {
  const AddTripDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Dialog.fullscreen(
      child: GlobalTripCreateScreen(
        onCreated: (tripId) {
          final messenger = ScaffoldMessenger.of(context);
          final router = GoRouter.of(context);
          ref.read(tripListViewModelProvider.notifier).loadTrips();
          Navigator.of(context).pop();
          messenger.showSnackBar(
            const SnackBar(content: Text('새 여행이 성공적으로 생성되었습니다!')),
          );
          router.go('/trips/$tripId');
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import '../widgets/add_schedule_dialog.dart';

class AddScheduleScreen extends StatelessWidget {
  final String tripId;
  final String initialDay;

  const AddScheduleScreen({
    super.key,
    required this.tripId,
    required this.initialDay,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: SafeArea(
        top: false,
        bottom: false,
        child: AddScheduleDialog(tripId: tripId, initialDay: initialDay),
      ),
    );
  }
}

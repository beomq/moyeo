import 'package:flutter/material.dart';
import 'package:moyeo/data/models/personal_visit.dart';

Future<DateTime?> pickPersonalVisitPeriodPart(
  BuildContext context, {
  required PersonalVisitDatePrecision precision,
  required DateTime? initial,
  required DateTime today,
  required String label,
}) async {
  final todayOnly = DateTime(today.year, today.month, today.day);
  if (precision == PersonalVisitDatePrecision.day) {
    return showDatePicker(
      context: context,
      initialDate:
          initial != null && !initial.isAfter(todayOnly) ? initial : todayOnly,
      firstDate: DateTime(1900),
      lastDate: todayOnly,
      helpText: label,
    );
  }

  final maxYear = today.year;
  final selectedYear = await showDialog<int>(
    context: context,
    builder:
        (_) => _YearPickerDialog(
          title: label,
          initialYear: (initial?.year ?? maxYear).clamp(1900, maxYear),
          maxYear: maxYear,
        ),
  );
  if (selectedYear == null || !context.mounted) return null;
  if (precision == PersonalVisitDatePrecision.year) {
    return DateTime(selectedYear, 1, 1);
  }

  final maxMonth = selectedYear == today.year ? today.month : 12;
  final selectedMonth = await showDialog<int>(
    context: context,
    builder:
        (_) => _MonthPickerDialog(
          title: label,
          year: selectedYear,
          initialMonth:
              initial?.year == selectedYear
                  ? initial!.month.clamp(1, maxMonth)
                  : maxMonth,
          maxMonth: maxMonth,
        ),
  );
  return selectedMonth == null ? null : DateTime(selectedYear, selectedMonth);
}

class _YearPickerDialog extends StatelessWidget {
  const _YearPickerDialog({
    required this.title,
    required this.initialYear,
    required this.maxYear,
  });
  final String title;
  final int initialYear;
  final int maxYear;

  @override
  Widget build(BuildContext context) {
    final years = [for (var year = maxYear; year >= 1900; year--) year];
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 320,
        height: 360,
        child: GridView.builder(
          key: const ValueKey('visit-year-picker'),
          itemCount: years.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            childAspectRatio: 1.8,
          ),
          itemBuilder: (context, index) {
            final year = years[index];
            return TextButton(
              autofocus: year == initialYear,
              onPressed: () => Navigator.pop(context, year),
              child: Text('$year년'),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
      ],
    );
  }
}

class _MonthPickerDialog extends StatelessWidget {
  const _MonthPickerDialog({
    required this.title,
    required this.year,
    required this.initialMonth,
    required this.maxMonth,
  });
  final String title;
  final int year;
  final int initialMonth;
  final int maxMonth;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('$title · $year년'),
    content: SizedBox(
      width: 320,
      child: GridView.count(
        key: const ValueKey('visit-month-picker'),
        shrinkWrap: true,
        crossAxisCount: 3,
        childAspectRatio: 1.8,
        children: [
          for (var month = 1; month <= maxMonth; month++)
            TextButton(
              autofocus: month == initialMonth,
              onPressed: () => Navigator.pop(context, month),
              child: Text('$month월'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
    ],
  );
}

import 'package:flutter/material.dart';

/// 기본 달력은 작년 안에서 고르면 종료일에만 연도를 붙인다.
/// 올해 안에서 고른 기간만 연도를 생략하고 나머지는 두 날짜를 같은 폭으로 쓴다.
class TripRangeCalendar extends GregorianCalendarDelegate {
  const TripRangeCalendar();

  @override
  String formatShortMonthDay(
    DateTime date,
    MaterialLocalizations localizations,
  ) {
    return date.year == now().year
        ? super.formatShortMonthDay(date, localizations)
        : formatShortDate(date, localizations);
  }

  @override
  String formatShortDate(DateTime date, MaterialLocalizations localizations) =>
      date.toIso8601String().substring(0, 10);
}

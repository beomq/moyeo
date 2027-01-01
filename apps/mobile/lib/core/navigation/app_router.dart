import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// 앱 라우트 경로 상수.
class AppRoutes {
  const AppRoutes._();

  static const String login = '/login';
  static const String trips = '/trips';

  static String expenseAdd(String tripId) => '/trips/$tripId/expense/add';

  /// [confirm]이면 정산을 막는 기록을 확인하는 자리까지 내려가 연다.
  static String expenseDetail(
    String tripId,
    String expenseId, {
    bool confirm = false,
  }) => '/trips/$tripId/expense/$expenseId${confirm ? '?confirm=1' : ''}';
  static String expenseEdit(
    String tripId,
    String expenseId, {
    bool confirm = false,
  }) => '/trips/$tripId/expense/$expenseId/edit${confirm ? '?confirm=1' : ''}';
  static String expenseSplit(String tripId, String expenseId) =>
      '/trips/$tripId/expense/$expenseId/split';
  static String scheduleDetail(String tripId, String scheduleId) =>
      '/trips/$tripId/schedule/$scheduleId';
}

/// 라우트 이동 헬퍼. UI 위젯에서 직접 문자열 리터럴을 쓰지 않도록 돕는다.
extension AppRouteNavigator on BuildContext {
  void goToLogin() => go(AppRoutes.login);
  void goToTrips() => go(AppRoutes.trips);

  void pushExpenseAdd(String tripId) => push(AppRoutes.expenseAdd(tripId));
  void pushExpenseDetail(String tripId, String expenseId) =>
      push(AppRoutes.expenseDetail(tripId, expenseId));
  void pushExpenseEdit(String tripId, String expenseId) =>
      push(AppRoutes.expenseEdit(tripId, expenseId));
  void pushExpenseSplit(String tripId, String expenseId) =>
      push(AppRoutes.expenseSplit(tripId, expenseId));
  void pushScheduleDetail(String tripId, String scheduleId) =>
      push(AppRoutes.scheduleDetail(tripId, scheduleId));
}

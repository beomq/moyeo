import 'package:go_router/go_router.dart';

import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/go_router_refresh_stream.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/presentation/auth/screens/login_screen.dart';
import 'package:moyeo/presentation/auth/screens/splash_screen.dart';
import 'package:moyeo/presentation/notification/screens/notification_screen.dart';
import 'package:moyeo/presentation/profile/screens/profile_screen.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/schedule/screens/add_schedule_screen.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/schedule/screens/schedule_reorder_screen.dart';

final appRouter = GoRouter(
  initialLocation: '/',
  refreshListenable: GoRouterRefreshStream(
    sl<AuthRepository>().authStateChanges,
  ),
  redirect: (context, state) {
    final loggedIn = sl<AuthRepository>().currentSession != null;
    final loc = state.matchedLocation;
    final atLogin = loc == '/login';
    final atSplash = loc == '/';

    if (atSplash) return null;
    if (!loggedIn && !atLogin) return '/login';
    if (loggedIn && atLogin) return '/trips';
    return null;
  },
  routes: [
    GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(
      path: '/notifications',
      builder: (context, state) => const NotificationScreen(),
    ),
    GoRoute(
      path: '/profile',
      builder: (context, state) => const ProfileScreen(),
    ),
    GoRoute(
      path: '/trips',
      builder: (context, state) => const TripListScreen(),
      routes: [
        GoRoute(
          path: ':tripId',
          builder: (context, state) {
            final tripId = state.pathParameters['tripId']!;
            return TripWorkspaceScreen(tripId: tripId);
          },
          routes: [
            GoRoute(
              path: 'schedule/add',
              builder: (context, state) {
                final tripId = state.pathParameters['tripId']!;
                final day = state.uri.queryParameters['day'] ?? '';
                return AddScheduleScreen(tripId: tripId, initialDay: day);
              },
            ),
            GoRoute(
              path: 'schedule/reorder',
              builder: (context, state) {
                final tripId = state.pathParameters['tripId']!;
                final startDate = state.uri.queryParameters['startDate'] ?? '';
                final endDate = state.uri.queryParameters['endDate'] ?? '';
                return ScheduleReorderScreen(
                  tripId: tripId,
                  tripStartDate: startDate,
                  tripEndDate: endDate,
                );
              },
            ),
            GoRoute(
              path: 'schedule/:scheduleId',
              builder: (context, state) {
                final tripId = state.pathParameters['tripId']!;
                final scheduleId = state.pathParameters['scheduleId']!;
                return TripScheduleDetailScreen(
                  tripId: tripId,
                  scheduleId: scheduleId,
                );
              },
            ),
            GoRoute(
              path: 'expense/add',
              builder: (context, state) {
                final tripId = state.pathParameters['tripId']!;
                final scheduleId = state.uri.queryParameters['scheduleId'];
                final expenseId = state.uri.queryParameters['expenseId'];
                return AddExpenseScreen(
                  tripId: tripId,
                  scheduleId: scheduleId,
                  expenseId: expenseId,
                );
              },
            ),
            GoRoute(
              path: 'expense/:expenseId',
              builder: (context, state) {
                final tripId = state.pathParameters['tripId']!;
                final expenseId = state.pathParameters['expenseId']!;
                return ExpenseDetailScreen(
                  tripId: tripId,
                  expenseId: expenseId,
                );
              },
              routes: [
                GoRoute(
                  path: 'edit',
                  builder: (context, state) {
                    final tripId = state.pathParameters['tripId']!;
                    final expenseId = state.pathParameters['expenseId']!;
                    return AddExpenseScreen(
                      tripId: tripId,
                      expenseId: expenseId,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  ],
);

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/app/global_trip_routes.dart';

import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/native_invite_link.dart';
import 'package:moyeo/core/util/go_router_refresh_stream.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/presentation/auth/screens/login_screen.dart';
import 'package:moyeo/presentation/notification/screens/notification_screen.dart';
import 'package:moyeo/presentation/profile/screens/profile_screen.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/schedule/screens/add_schedule_screen.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/schedule/screens/schedule_reorder_screen.dart';
import 'package:moyeo/presentation/invites/screens/invite_acceptance_screen.dart';

/// Builds a short fade [CustomTransitionPage] for detail/add/edit routes.
CustomTransitionPage<void> _buildFadePage({
  required LocalKey key,
  required Widget child,
}) {
  return CustomTransitionPage<void>(
    key: key,
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(opacity: animation, child: child);
    },
    transitionDuration: const Duration(milliseconds: 200),
  );
}

String? _validatedInviteNext(Uri loginUri) {
  final next = loginUri.queryParameters['next'];
  if (next == null) return null;
  final uri = Uri.tryParse(next);
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.length != 2 ||
      uri.pathSegments.first != 'invite') {
    return null;
  }
  final canonical = Uri(
    scheme: 'com.beomseok.moyeo',
    host: 'trips',
    path: uri.path,
  );
  return parseNativeInviteLink(canonical) == null ? null : uri.path;
}

GoRouter buildAppRouter(
  AuthRepository repository, {
  required PendingInviteStore pendingInviteStore,
  WidgetBuilder? loginBuilder,
  WidgetBuilder? tripsBuilder,
}) {
  final refresh = GoRouterRefreshStream(repository.authStateChanges);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final loggedIn = repository.currentSession != null;
      final loc = state.matchedLocation;
      final atLogin = loc == '/login';
      final atSplash = loc == '/';
      final incomingInvite = parseInviteLink(state.uri);

      if (incomingInvite != null) {
        final internalPath = '/invite/${incomingInvite.token}';
        if (state.uri.hasScheme || state.uri.path != internalPath) {
          return internalPath;
        }
      }

      final internalToken = _internalInviteToken(state.uri);
      final atInviteEntry =
          loc == '/invite' || loc.startsWith('/trips/invite/');
      if (atInviteEntry && incomingInvite == null) {
        return loggedIn ? '/trips' : '/login';
      }

      if (atSplash) {
        final pending = pendingInviteStore.token;
        if (pending == null) return loggedIn ? '/trips' : '/login';
        final path = '/invite/$pending';
        return loggedIn
            ? path
            : Uri(path: '/login', queryParameters: {'next': path}).toString();
      }
      if (!loggedIn && internalToken != null) {
        unawaited(_rememberPending(pendingInviteStore, internalToken));
        return Uri(
          path: '/login',
          queryParameters: {'next': '/invite/$internalToken'},
        ).toString();
      }
      if (!loggedIn && !atLogin) return '/login';
      if (loggedIn && atLogin) {
        final next = _validatedInviteNext(state.uri);
        final pending = pendingInviteStore.token;
        return next ?? (pending == null ? '/trips' : '/invite/$pending');
      }
      return null;
    },
    routes: [
      ...globalTripRoutes(),
      GoRoute(
        path: '/',
        // The native launch screen already owns app startup branding.
        // This builder is only a redirect anchor and is never presented.
        builder: (context, state) => const SizedBox.shrink(),
      ),
      GoRoute(
        path: '/login',
        builder:
            (context, state) =>
                loginBuilder?.call(context) ?? const LoginScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationScreen(),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/invite',
        builder:
            (context, state) =>
                const Scaffold(body: Center(child: Text('유효하지 않은 초대 링크입니다.'))),
      ),
      GoRoute(
        path: '/trips/invite/:token',
        builder:
            (context, state) =>
                const Scaffold(body: Center(child: Text('유효하지 않은 초대 링크입니다.'))),
      ),
      GoRoute(
        path: '/invite/:token',
        builder: (context, state) {
          final token = state.pathParameters['token'];
          if (token == null) {
            return const Scaffold(
              body: Center(child: Text('유효하지 않은 초대 링크입니다.')),
            );
          }
          final canonical = Uri(
            scheme: 'com.beomseok.moyeo',
            host: 'trips',
            path: '/invite/$token',
          );
          return parseNativeInviteLink(canonical) == null
              ? const Scaffold(body: Center(child: Text('유효하지 않은 초대 링크입니다.')))
              : InviteAcceptanceScreen(token: token);
        },
      ),
      GoRoute(
        path: '/trips',
        builder:
            (context, state) =>
                tripsBuilder?.call(context) ?? const TripListScreen(),
        routes: [
          GoRoute(
            path: ':tripId',
            builder: (context, state) {
              final tripId = state.pathParameters['tripId']!;
              return TripWorkspaceScreen(tripId: tripId);
            },
            routes: [
              ...tripGlobalFeatureRoutes(),
              GoRoute(
                path: 'schedule/add',
                pageBuilder: (context, state) {
                  final tripId = state.pathParameters['tripId']!;
                  final day = state.uri.queryParameters['day'] ?? '';
                  return _buildFadePage(
                    key: state.pageKey,
                    child: AddScheduleScreen(tripId: tripId, initialDay: day),
                  );
                },
              ),
              GoRoute(
                path: 'schedule/reorder',
                pageBuilder: (context, state) {
                  final tripId = state.pathParameters['tripId']!;
                  final startDate =
                      state.uri.queryParameters['startDate'] ?? '';
                  final endDate = state.uri.queryParameters['endDate'] ?? '';
                  return _buildFadePage(
                    key: state.pageKey,
                    child: ScheduleReorderScreen(
                      tripId: tripId,
                      tripStartDate: startDate,
                      tripEndDate: endDate,
                    ),
                  );
                },
              ),
              GoRoute(
                path: 'schedule/:scheduleId',
                pageBuilder: (context, state) {
                  final tripId = state.pathParameters['tripId']!;
                  final scheduleId = state.pathParameters['scheduleId']!;
                  return _buildFadePage(
                    key: state.pageKey,
                    child: TripScheduleDetailScreen(
                      tripId: tripId,
                      scheduleId: scheduleId,
                    ),
                  );
                },
              ),
              GoRoute(
                path: 'expense/add',
                pageBuilder: (context, state) {
                  final tripId = state.pathParameters['tripId']!;
                  final scheduleId = state.uri.queryParameters['scheduleId'];
                  final expenseId = state.uri.queryParameters['expenseId'];
                  return _buildFadePage(
                    key: state.pageKey,
                    child: AddExpenseScreen(
                      tripId: tripId,
                      scheduleId: scheduleId,
                      expenseId: expenseId,
                    ),
                  );
                },
              ),
              GoRoute(
                path: 'expense/:expenseId',
                pageBuilder: (context, state) {
                  final tripId = state.pathParameters['tripId']!;
                  final expenseId = state.pathParameters['expenseId']!;
                  return _buildFadePage(
                    key: state.pageKey,
                    child: ExpenseDetailScreen(
                      tripId: tripId,
                      expenseId: expenseId,
                    ),
                  );
                },
                routes: [
                  GoRoute(
                    path: 'edit',
                    pageBuilder: (context, state) {
                      final tripId = state.pathParameters['tripId']!;
                      final expenseId = state.pathParameters['expenseId']!;
                      return _buildFadePage(
                        key: state.pageKey,
                        child: AddExpenseScreen(
                          tripId: tripId,
                          expenseId: expenseId,
                        ),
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
}

String? _internalInviteToken(Uri uri) {
  if (uri.hasScheme ||
      uri.hasAuthority ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.length != 2 ||
      uri.pathSegments.first != 'invite') {
    return null;
  }
  final parsed = parseInviteInput(uri.pathSegments.last);
  return parsed?.token == uri.pathSegments.last ? parsed?.token : null;
}

Future<void> _rememberPending(PendingInviteStore store, String token) async {
  final result = await store.remember(token);
  result.when(
    success: (_) {},
    failure: (_) => debugPrint('Pending invite persistence failed'),
  );
}

final appRouter = buildAppRouter(
  sl<AuthRepository>(),
  pendingInviteStore: sl<PendingInviteStore>(),
);

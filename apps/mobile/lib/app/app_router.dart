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

class _InvalidInvite extends StatelessWidget {
  const _InvalidInvite();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('쓸 수 없는 초대 링크예요.'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go('/trips'),
              child: const Text('여행 목록으로'),
            ),
          ],
        ),
      ),
    ),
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
                loginBuilder?.call(context) ??
                LoginScreen(
                  invited:
                      _validatedInviteNext(state.uri) != null ||
                      pendingInviteStore.token != null,
                ),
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
        builder: (context, state) => const _InvalidInvite(),
      ),
      GoRoute(
        path: '/trips/invite/:token',
        builder: (context, state) => const _InvalidInvite(),
      ),
      GoRoute(
        path: '/invite/:token',
        builder: (context, state) {
          final token = state.pathParameters['token'];
          if (token == null) {
            return const _InvalidInvite();
          }
          final canonical = Uri(
            scheme: 'com.beomseok.moyeo',
            host: 'trips',
            path: '/invite/$token',
          );
          return parseNativeInviteLink(canonical) == null
              ? const _InvalidInvite()
              : InviteAcceptanceScreen(key: ValueKey(token), token: token);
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
              return TripWorkspaceScreen(
                tripId: tripId,
                openExpenses: state.uri.queryParameters['tab'] == 'expenses',
                request: state.extra,
              );
            },
            routes: [
              ...tripGlobalFeatureRoutes(),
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
                  final startDate =
                      state.uri.queryParameters['startDate'] ?? '';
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
                    draft: state.extra as ExpenseDraft?,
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
                    confirm: state.uri.queryParameters['confirm'] == '1',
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
                        confirm: state.uri.queryParameters['confirm'] == '1',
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

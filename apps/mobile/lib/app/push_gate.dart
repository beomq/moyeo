import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moyeo/core/util/push_inbox.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/notification/widgets/push_offer_sheet.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

/// Stands between the phone's notifications and the app: a press opens its
/// trip, one that arrives while the app is open is told quietly, and somebody
/// who travels with others is asked once whether he wants them.
class PushGate extends ConsumerStatefulWidget {
  const PushGate({
    super.key,
    required this.router,
    required this.push,
    required this.inbox,
    required this.child,
  });

  final GoRouter router;
  final PushNotificationHelper push;
  final PushInbox? inbox;
  final Widget child;

  @override
  ConsumerState<PushGate> createState() => _PushGateState();
}

class _PushGateState extends ConsumerState<PushGate> {
  static const _answered = 'push_offer_answered';

  final _messages = <StreamSubscription<PushNotice>>[];
  late final AppLifecycleListener _lifecycle;
  ProviderSubscription<bool>? _company;
  String? _tripId;
  bool _offered = false;

  GoRouterDelegate get _location => widget.router.routerDelegate;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(refreshNotifications(ref)),
    );
    _location.addListener(_considerOffer);
    widget.push.status.addListener(_considerOffer);
    if (widget.inbox case final inbox?) {
      _messages
        ..add(inbox.pressed.listen(_open))
        ..add(inbox.arrived.listen(_tell));
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final notice = await inbox.launch();
        if (mounted && notice != null) _open(notice);
      });
    }
  }

  @override
  void dispose() {
    for (final subscription in _messages) {
      unawaited(subscription.cancel());
    }
    _lifecycle.dispose();
    _location.removeListener(_considerOffer);
    widget.push.status.removeListener(_considerOffer);
    _company?.close();
    super.dispose();
  }

  void _open(PushNotice notice) {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null || notice.recipient != viewer.userId) return;
    // On top of whatever is open, so that a half-written expense is still
    // there on the way back. The trip itself is only turned to the right tab.
    final here = _location.state.uri.path == Uri.parse(notice.url).path;
    if (here) {
      widget.router.go(notice.url, extra: notice.id);
    } else {
      unawaited(widget.router.push(notice.url, extra: notice.id));
    }
    unawaited(readPushedNotice(ref, viewer, notice.id));
  }

  void _tell(PushNotice notice) {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null || notice.recipient != viewer.userId) return;
    unawaited(refreshNotifications(ref));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(notice.body),
        persist: false,
        action: SnackBarAction(label: '보기', onPressed: () => _open(notice)),
      ),
    );
  }

  void _considerOffer() {
    if (_location.currentConfiguration.isEmpty) return;
    final state = _location.state;
    final tripId = state.pathParameters['tripId'];
    final atTrip = tripId != null && state.uri.path == '/trips/$tripId';
    final next =
        atTrip && !_offered && widget.push.status.value == PushStatus.notAsked
            ? tripId
            : null;
    if (next == _tripId) return;
    _tripId = next;
    _company?.close();
    _company = null;
    if (next == null) return;
    _company = ref.listenManual(
      currentUserTripWorkspaceProvider(next).select(
        (workspace) =>
            workspace.whenOrNull(
              success:
                  (trip) =>
                      trip.members.where((m) => m.status == 'accepted').length >
                      1,
            ) ??
            false,
      ),
      (_, hasCompany) {
        if (hasCompany) unawaited(_offer(next));
      },
      fireImmediately: true,
    );
  }

  Future<void> _offer(String tripId) async {
    if (_offered) return;
    _offered = true;
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool(_answered) == true) return;
    // The address changes before its page is built. A sheet opened now would
    // end up under the trip.
    await WidgetsBinding.instance.endOfFrame;
    final navigator = _location.navigatorKey.currentContext;
    if (navigator == null || !navigator.mounted || _tripId != tripId) {
      _offered = false;
      return;
    }
    final wanted = await showPushOffer(navigator);
    await preferences.setBool(_answered, true);
    if (wanted) await widget.push.ask();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

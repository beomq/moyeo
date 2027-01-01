import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/notification_repository.dart';

// The trip header never constructs the paginated inbox. Only the inbox
// initiates mutations, so a refresh cannot start during a pending write.
class _UnreadCount extends Notifier<int> {
  int _revision = 0;
  Future<bool>? _loading;

  @override
  int build() {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    ref.onDispose(() {
      _revision++;
      _loading = null;
    });
    if (viewer != null) _loading = _fetch(viewer);
    return 0;
  }

  Future<bool> refresh(WorkspaceViewerIdentity viewer, {required bool force}) {
    if (force) _loading = null;
    return _loading ??= _fetch(viewer);
  }

  Future<bool> _fetch(WorkspaceViewerIdentity viewer) async {
    final revision = ++_revision;
    try {
      final count = await Future.sync(
        () => sl<NotificationRepository>().unread(viewer.userId),
      );
      if (revision != _revision ||
          ref.read(currentWorkspaceViewerProvider) != viewer) {
        return false;
      }
      if (count < 0) throw const FormatException('잘못된 미확인 수');
      state = count;
      return true;
    } catch (_) {
      return false;
    } finally {
      if (revision == _revision) _loading = null;
    }
  }

  int removeUnread(bool unread) {
    _revision++;
    _loading = null;
    if (!unread || state == 0) return 0;
    state--;
    return 1;
  }

  void restore(int delta) => state += delta;
}

final _unreadProvider = NotifierProvider<_UnreadCount, int>(_UnreadCount.new);
final notificationUnreadCountProvider = Provider<int>(
  (ref) => ref.watch(_unreadProvider),
);

class NotificationViewModel extends Notifier<List<NotificationItem>> {
  WorkspaceViewerIdentity? _viewer;
  int _request = 0;
  bool _failed = false;
  bool _loading = false;
  final _pending = <String>{};

  bool get failed => _failed;
  bool get loading => _loading;
  bool busy(String id) => _pending.contains(id);

  @override
  List<NotificationItem> build() {
    _viewer = ref.watch(currentWorkspaceViewerProvider);
    _pending.clear();
    _failed = false;
    _loading = _viewer != null;
    ref.onDispose(() {
      _viewer = null;
      _pending.clear();
      _request++;
    });
    if (_loading) unawaited(_load(force: false));
    return [];
  }

  bool _active(WorkspaceViewerIdentity viewer) =>
      _viewer == viewer && ref.read(currentWorkspaceViewerProvider) == viewer;

  Future<void> loadNotifications() => _load(force: true);

  Future<void> _load({required bool force}) async {
    final viewer = _viewer;
    if (viewer == null || _pending.isNotEmpty) return;
    final request = ++_request;
    bool current() => request == _request && _active(viewer);
    _loading = true;
    _failed = false;
    try {
      final store = sl<NotificationRepository>();
      final rows = <NotificationItem>[];
      final counted = await ref.read(_unreadProvider.notifier)
          .refresh(viewer, force: force);
      if (!current()) return;
      if (!counted) throw StateError('미확인 수 조회 실패');
      while (current()) {
        final page = await store.page(viewer.userId, rows.lastOrNull);
        if (!current()) return;
        if (page.any((row) => row.userId != viewer.userId) ||
            (rows.isNotEmpty && page.lastOrNull?.id == rows.last.id)) {
          throw const FormatException('잘못된 알림 목록');
        }
        rows.addAll(page);
        if (page.length < NotificationRepository.pageSize) break;
      }
      if (!current()) return;
      _loading = false;
      state = rows;
    } catch (_) {
      if (!current()) return;
      _failed = true;
      _loading = false;
      state = [...state];
    }
  }

  Future<void> markAsRead(String id) => _change(id, delete: false);
  Future<void> deleteNotification(String id) => _change(id, delete: true);

  Future<void> _change(String id, {required bool delete}) async {
    final viewer = _viewer;
    if (viewer == null || !_active(viewer)) return;
    final item = state.where((row) => row.id == id).firstOrNull;
    if (item == null || (!delete && item.isRead) || !_pending.add(id)) return;
    _request++;
    _loading = false;
    final count = ref.read(_unreadProvider.notifier);
    final delta = count.removeUnread(!item.isRead);
    state = [
      for (final row in state)
        if (row.id != id) row else if (!delete) row.copyWith(isRead: true),
    ];
    try {
      await sl<NotificationRepository>().change(viewer.userId, id, delete: delete);
      if (!_active(viewer)) return;
      _pending.remove(id);
      if (!delete) state = [...state];
    } catch (_) {
      if (!_active(viewer)) return;
      _pending.remove(id);
      _failed = true;
      count.restore(delta);
      state = [item, ...state.where((row) => row.id != id)]..sort((a, b) {
        final date = b.createdAt.compareTo(a.createdAt);
        return date == 0 ? b.id.compareTo(a.id) : date;
      });
    }
  }
}

final notificationViewModelProvider =
    NotifierProvider<NotificationViewModel, List<NotificationItem>>(
      NotificationViewModel.new,
    );

/// Reads again what the badge shows, and the list if somebody has it open.
Future<void> refreshNotifications(WidgetRef ref) async {
  final viewer = ref.read(currentWorkspaceViewerProvider);
  if (viewer == null) return;
  if (ref.exists(notificationViewModelProvider)) {
    await ref.read(notificationViewModelProvider.notifier).loadNotifications();
  } else if (ref.exists(_unreadProvider)) {
    await ref.read(_unreadProvider.notifier).refresh(viewer, force: true);
  }
}

/// A notice opened from the phone's own screen is read in the list too.
Future<void> readPushedNotice(
  WidgetRef ref,
  WorkspaceViewerIdentity viewer,
  String? id,
) async {
  if (id != null) {
    try {
      await sl<NotificationRepository>().change(
        viewer.userId,
        id,
        delete: false,
      );
    } catch (_) {
      // Deleted meanwhile, or no connection: the list still tells the truth.
      debugPrint('Pushed notice was not marked as read');
    }
  }
  if (ref.context.mounted) await refreshNotifications(ref);
}

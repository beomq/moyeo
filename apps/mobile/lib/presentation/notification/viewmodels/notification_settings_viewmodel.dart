import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/notification_settings_repository.dart';

class NotificationSettingsViewModel
    extends AutoDisposeAsyncNotifier<NotificationSettings> {
  Future<void> _writes = Future.value();
  int _latest = 0;
  var _saved = const NotificationSettings();

  @override
  Future<NotificationSettings> build() async {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    if (viewer == null) return const NotificationSettings();
    return _saved = await sl<NotificationSettingsRepository>().read(
      viewer.userId,
    );
  }

  /// Shows [next] at once and answers whether the server has it. When it has
  /// not, the switches go back to what was saved last.
  Future<bool> change(NotificationSettings next) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null) return false;
    final turn = ++_latest;
    state = AsyncData(next);
    final link = ref.keepAlive();
    // One after the other: the last press decides, not the last answer.
    final write = _writes.then(
      (_) => sl<NotificationSettingsRepository>().save(viewer.userId, next),
    );
    _writes = write.then((_) {}, onError: (Object _) {});
    try {
      await write;
      _saved = next;
      return true;
    } catch (_) {
      // Every write carries all switches, so a newer one makes up for this.
      if (turn != _latest) return true;
      if (ref.read(currentWorkspaceViewerProvider) == viewer) {
        state = AsyncData(_saved);
      }
      return false;
    } finally {
      link.close();
    }
  }
}

final notificationSettingsProvider = AsyncNotifierProvider.autoDispose<
  NotificationSettingsViewModel,
  NotificationSettings
>(NotificationSettingsViewModel.new);

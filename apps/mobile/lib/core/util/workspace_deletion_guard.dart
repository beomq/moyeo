import 'package:moyeo/core/util/local_cache_helper.dart';

/// Rejects work that began before a workspace was successfully deleted.
///
/// A guard is shared by the workspace providers in one [ProviderContainer].
/// Its tombstone remains for the lifetime of that container, so re-entering a
/// deleted viewer/trip pair cannot reuse an in-memory or delayed result.
class WorkspaceDeletionGuard {
  final Map<ViewerWorkspaceKey, int> _epochs = {};
  final Set<ViewerWorkspaceKey> _tombstones = {};

  int capture(ViewerWorkspaceKey key) => _epochs[key] ?? 0;

  bool isCurrent(ViewerWorkspaceKey key, int epoch) =>
      !_tombstones.contains(key) && capture(key) == epoch;

  bool isDeleted(ViewerWorkspaceKey key) => _tombstones.contains(key);

  void markDeleted(ViewerWorkspaceKey key) {
    if (_tombstones.add(key)) {
      _epochs[key] = capture(key) + 1;
    }
  }
}

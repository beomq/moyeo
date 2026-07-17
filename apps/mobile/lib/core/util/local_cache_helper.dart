import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moyeo/data/mappers/expense_mapper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:path_provider/path_provider.dart';

/// A stable cache identity for one authenticated viewer's trip workspace.
///
/// The schema version is intentionally part of both the typed key and the file
/// envelope. A cache is never portable between viewers, even when they share a
/// trip id.
@immutable
class ViewerWorkspaceKey {
  const ViewerWorkspaceKey({required this.userId, required this.tripId})
    : assert(userId != ''),
      assert(tripId != '');

  static const schemaVersion = 2;

  final String userId;
  final String tripId;

  int get version => schemaVersion;

  String get cacheFileName =>
      'workspace_v${schemaVersion}_${_encodeSegment(userId)}_${_encodeSegment(tripId)}.json';

  static String filePrefixForUser(String userId) =>
      'workspace_v${schemaVersion}_${_encodeSegment(userId)}_';

  static String _encodeSegment(String value) =>
      base64Url.encode(utf8.encode(value)).replaceAll('=', '');

  @override
  bool operator ==(Object other) =>
      other is ViewerWorkspaceKey &&
      other.userId == userId &&
      other.tripId == tripId;

  @override
  int get hashCode => Object.hash(userId, tripId);
}

/// Testable boundary around the persistent workspace cache.
abstract interface class WorkspaceCacheStore {
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key);

  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  });

  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key);
}

class LocalWorkspaceCacheStore implements WorkspaceCacheStore {
  const LocalWorkspaceCacheStore();

  @override
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key) =>
      LocalCacheHelper.readWorkspaceCache(key);

  @override
  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  }) =>
      LocalCacheHelper.saveWorkspaceCache(key, workspace, isCurrent: isCurrent);

  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) =>
      LocalCacheHelper.deleteWorkspaceCache(key);
}

/// Auth lifecycle boundary for removing viewer-owned persistent workspace data.
abstract interface class WorkspaceCacheCleaner {
  Future<void> clearViewerCaches(String userId);

  Future<void> clearLegacyCaches();
}

class LocalWorkspaceCacheCleaner implements WorkspaceCacheCleaner {
  const LocalWorkspaceCacheCleaner();

  @override
  Future<void> clearViewerCaches(String userId) =>
      LocalCacheHelper.deleteWorkspaceCachesForUser(userId);

  @override
  Future<void> clearLegacyCaches() =>
      LocalCacheHelper.deleteLegacyWorkspaceCaches();
}

class LocalCacheHelper {
  static Future<Directory> Function()? _cacheDirectoryProvider;

  @visibleForTesting
  static void debugSetCacheDirectoryProvider(
    Future<Directory> Function()? provider,
  ) {
    _cacheDirectoryProvider = provider;
  }

  static Future<Directory> _getCacheDirectory() =>
      _cacheDirectoryProvider?.call() ?? getApplicationDocumentsDirectory();

  static Future<File> _getCacheFile(
    ViewerWorkspaceKey key,
    Directory directory,
  ) async => File('${directory.path}/${key.cacheFileName}');

  static File _legacyCacheFile(ViewerWorkspaceKey key, Directory directory) =>
      File('${directory.path}/workspace_${key.tripId}.json');

  /// Saves only the canonical, sanitized workspace for [key.userId].
  static Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    bool Function()? isCurrent,
  }) async {
    try {
      if (workspace.trip.id != key.tripId || !_isCurrent(isCurrent)) {
        return;
      }

      final directory = await _getCacheDirectory();
      if (!_isCurrent(isCurrent)) {
        return;
      }
      await _deleteLegacyCacheForTrip(key, directory);
      final sanitized = sanitizeTripWorkspaceForViewer(
        workspace: workspace,
        viewerId: key.userId,
      );
      final file = await _getCacheFile(key, directory);
      final payload = <String, dynamic>{
        'schemaVersion': ViewerWorkspaceKey.schemaVersion,
        'userId': key.userId,
        'tripId': key.tripId,
        'workspace': sanitized.toJson(),
      };
      if (!_isCurrent(isCurrent)) {
        return;
      }
      await file.writeAsString(jsonEncode(payload));
      if (!_isCurrent(isCurrent)) {
        await _deleteFile(file);
      }
    } catch (_) {
      // Cache failures must not prevent the workspace from remaining usable.
    }
  }

  /// Reads only a matching v2 envelope. Invalid, corrupt, and mismatched files
  /// are deleted without exposing their contents to the UI.
  static Future<TripWorkspace?> readWorkspaceCache(
    ViewerWorkspaceKey key,
  ) async {
    File? cacheFile;
    try {
      final directory = await _getCacheDirectory();
      await _deleteLegacyCacheForTrip(key, directory);
      cacheFile = await _getCacheFile(key, directory);
      if (!await cacheFile.exists()) {
        return null;
      }

      final decoded = jsonDecode(await cacheFile.readAsString());
      if (decoded is! Map<String, dynamic> ||
          decoded['schemaVersion'] != ViewerWorkspaceKey.schemaVersion ||
          decoded['userId'] != key.userId ||
          decoded['tripId'] != key.tripId ||
          decoded['workspace'] is! Map<String, dynamic>) {
        await _deleteFile(cacheFile);
        return null;
      }

      final workspace = TripWorkspace.fromJson(
        decoded['workspace'] as Map<String, dynamic>,
      );
      if (workspace.trip.id != key.tripId) {
        await _deleteFile(cacheFile);
        return null;
      }

      return sanitizeTripWorkspaceForViewer(
        workspace: workspace,
        viewerId: key.userId,
      );
    } catch (_) {
      if (cacheFile != null) {
        await _deleteFile(cacheFile);
      }
      return null;
    }
  }

  /// Deletes one viewer/trip cache. The obsolete trip-only file is removed
  /// without decoding it as well.
  static Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {
    try {
      final directory = await _getCacheDirectory();
      await _deleteFile(await _getCacheFile(key, directory));
      await _deleteLegacyCacheForTrip(key, directory);
    } catch (_) {
      // Best-effort cleanup only.
    }
  }

  /// Removes all v2 files owned by one viewer, for logout/account erasure.
  static Future<void> deleteWorkspaceCachesForUser(String userId) async {
    try {
      final directory = await _getCacheDirectory();
      final prefix = ViewerWorkspaceKey.filePrefixForUser(userId);
      await for (final entity in directory.list()) {
        if (entity is! File || !_fileName(entity).startsWith(prefix)) {
          continue;
        }
        await _deleteFile(entity);
      }
    } catch (_) {
      // Best-effort cleanup only.
    }
  }

  /// Removes all obsolete trip-only files without ever decoding them.
  static Future<void> deleteLegacyWorkspaceCaches() async {
    try {
      final directory = await _getCacheDirectory();
      await for (final entity in directory.list()) {
        if (entity is! File || !_isLegacyWorkspaceFile(entity)) {
          continue;
        }
        await _deleteFile(entity);
      }
    } catch (_) {
      // Best-effort cleanup only.
    }
  }

  static Future<void> _deleteLegacyCacheForTrip(
    ViewerWorkspaceKey key,
    Directory directory,
  ) => _deleteFile(_legacyCacheFile(key, directory));

  static bool _isLegacyWorkspaceFile(File file) {
    final name = _fileName(file);
    return name.startsWith('workspace_') &&
        !name.startsWith('workspace_v${ViewerWorkspaceKey.schemaVersion}_') &&
        name.endsWith('.json');
  }

  static String _fileName(File file) => file.uri.pathSegments.last;

  static bool _isCurrent(bool Function()? isCurrent) =>
      isCurrent?.call() ?? true;

  static Future<void> _deleteFile(File file) async {
    if (await file.exists()) {
      await file.delete();
    }
  }
}

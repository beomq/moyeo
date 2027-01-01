import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moyeo/core/util/storage_url.dart';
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
  static int _writeSequence = 0;
  // Only live operations are retained. A sign-out can be waiting on the
  // directory while the same account signs in again and publishes a new file.
  static final _writers = <String, Object>{};
  static final _readers = <String, Object>{};
  static final _cleanups = <Set<String>, String>{};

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

  // 작업공간과 함께 로그아웃 때 지우되, 점을 넣어 인코딩한 여행 ID와 구별한다.
  static String _listName(String userId) =>
      '${ViewerWorkspaceKey.filePrefixForUser(userId)}list.v1.json';

  static Future<void> saveTripList(
    String userId,
    List<Trip> trips, {
    required bool Function() isCurrent,
  }) async {
    if (userId.isEmpty || !isCurrent()) return;
    final name = _listName(userId);
    _readers.remove(name);
    final ticket = _writers[name] = Object();
    bool current() => _writers[name] == ticket && isCurrent();
    try {
      final directory = await _getCacheDirectory();
      if (!current()) return;
      final payload = {
        'userId': userId,
        'trips': [
          for (final trip in trips)
            {
              'id': trip.id,
              'title': trip.title,
              'startDate': trip.startDate,
              'endDate': trip.endDate,
              'baseCurrency': trip.baseCurrency,
            },
        ],
      };
      await _publish(directory, name, payload, current);
    } catch (_) {
      // 기기에 쓸 수 없어도 서버에서 읽은 목록은 그대로 사용한다.
    } finally {
      if (_writers[name] == ticket) _writers.remove(name);
    }
  }

  static Future<List<Trip>?> readTripList(String userId) async {
    if (userId.isEmpty) return null;
    final name = _listName(userId);
    if (_cleanups.entries.any(
      (e) => name.startsWith(e.value) && !e.key.contains(name),
    )) {
      return null;
    }
    final ticket = _readers[name] = Object();
    try {
      final directory = await _getCacheDirectory();
      final raw = await File('${directory.path}/$name').readAsString();
      if (_readers[name] != ticket) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['userId'] != userId) return null;
      return [
        for (final row in data['trips'] as List)
          Trip.fromJson({
            ...row as Map<String, dynamic>,
            'description': '',
            'gphotosAlbumUrl': null,
          }),
      ];
    } catch (_) {
      return null;
    } finally {
      if (_readers[name] == ticket) _readers.remove(name);
    }
  }

  static Future<void> _publish(
    Directory directory,
    String name,
    Map<String, dynamic> payload,
    bool Function() current,
  ) async {
    final path = '${directory.path}/$name';
    final pending = File('$path.$pid.${++_writeSequence}.pending');
    try {
      await pending.writeAsString(jsonEncode(payload));
      // 검사와 게시 사이에 로그아웃이나 새 쓰기가 끼어들 수 없도록 한다.
      if (current()) {
        pending.renameSync(path);
        for (final published in _cleanups.keys) {
          published.add(name);
        }
      }
    } finally {
      await _deleteFile(pending);
    }
  }

  /// 홈에서는 읽지 않는 목록. 빈 채로는 '없음'인지 아직 안 읽은 것인지 알 수 없어
  /// 파일에 적지 않는다.
  static const _readOnDemand = ['expenses', 'photos', 'shoppingItems'];

  /// Saves only the canonical, sanitized workspace for [key.userId].
  static Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    bool Function()? isCurrent,
  }) async {
    if (workspace.trip.id != key.tripId || !_isCurrent(isCurrent)) return;
    _readers.remove(key.cacheFileName);
    final token = _writers[key.cacheFileName] = Object();
    bool current() =>
        _writers[key.cacheFileName] == token && _isCurrent(isCurrent);
    try {
      final directory = await _getCacheDirectory();
      if (!current()) {
        return;
      }
      await _deleteLegacyCacheForTrip(key, directory);
      final sanitized = cacheableWorkspace(
        workspace: workspace,
        viewerId: key.userId,
      );
      final payload = <String, dynamic>{
        'schemaVersion': ViewerWorkspaceKey.schemaVersion,
        'userId': key.userId,
        'tripId': key.tripId,
        'workspace':
            sanitized.toJson()..removeWhere(
              (name, rows) =>
                  _readOnDemand.contains(name) && (rows as List).isEmpty,
            ),
      };
      if (!current()) {
        return;
      }
      await _publish(directory, key.cacheFileName, payload, current);
    } catch (_) {
      // Cache failures must not prevent the workspace from remaining usable.
    } finally {
      if (_writers[key.cacheFileName] == token) {
        _writers.remove(key.cacheFileName);
      }
    }
  }

  /// Reads only a matching v2 envelope. Invalid, corrupt, and mismatched files
  /// are deleted without exposing their contents to the UI.
  static Future<TripWorkspace?> readWorkspaceCache(
    ViewerWorkspaceKey key,
  ) async {
    if (_cleanups.entries.any(
      (e) =>
          key.cacheFileName.startsWith(e.value) &&
          !e.key.contains(key.cacheFileName),
    )) {
      return null;
    }
    final name = key.cacheFileName;
    final ticket = _readers[name] = Object();
    bool canRepair() => _readers[name] == ticket && !_writers.containsKey(name);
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
        if (canRepair() && cacheFile.existsSync()) cacheFile.deleteSync();
        return null;
      }

      final workspace = TripWorkspace.fromJson({
        for (final name in _readOnDemand) name: const <dynamic>[],
        ...decoded['workspace'] as Map<String, dynamic>,
      });
      if (workspace.trip.id != key.tripId) {
        if (canRepair() && cacheFile.existsSync()) cacheFile.deleteSync();
        return null;
      }

      final sanitized = cacheableWorkspace(
        workspace: workspace,
        viewerId: key.userId,
      );
      if (workspace.trip.description != sanitized.trip.description &&
          canRepair()) {
        // Remove a legacy capability even if the subsequent rewrite fails.
        // No await between ticket verification and registering the new writer.
        if (cacheFile.existsSync()) cacheFile.deleteSync();
        await saveWorkspaceCache(key, sanitized);
      }
      return sanitized;
    } catch (_) {
      if (cacheFile != null && canRepair() && cacheFile.existsSync()) {
        cacheFile.deleteSync();
      }
      return null;
    } finally {
      if (_readers[name] == ticket) _readers.remove(name);
    }
  }

  static TripWorkspace cacheableWorkspace({
    required TripWorkspace workspace,
    required String viewerId,
  }) {
    final trip = workspace.trip;
    final description = cacheableTripDescription(trip.description);
    return sanitizeTripWorkspaceForViewer(
      workspace:
          description == trip.description
              ? workspace
              : workspace.copyWith(
                trip: trip.copyWith(description: description),
              ),
      viewerId: viewerId,
    );
  }

  /// Deletes one viewer/trip cache. The obsolete trip-only file is removed
  /// without decoding it as well.
  static Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {
    final newer = <String>{};
    _cleanups[newer] = key.cacheFileName;
    _readers.remove(key.cacheFileName);
    _writers.remove(key.cacheFileName);
    try {
      final directory = await _getCacheDirectory();
      final file = await _getCacheFile(key, directory);
      if (!newer.contains(key.cacheFileName) && file.existsSync()) {
        file.deleteSync();
      }
      await _deleteLegacyCacheForTrip(key, directory);
    } catch (_) {
      // Best-effort cleanup only.
    } finally {
      _cleanups.remove(newer);
    }
  }

  /// Removes all v2 files owned by one viewer, for logout/account erasure.
  static Future<void> deleteWorkspaceCachesForUser(String userId) async {
    final prefix = ViewerWorkspaceKey.filePrefixForUser(userId);
    final newer = <String>{};
    _cleanups[newer] = prefix;
    _readers.removeWhere((name, _) => name.startsWith(prefix));
    _writers.removeWhere((name, _) => name.startsWith(prefix));
    try {
      final directory = await _getCacheDirectory();
      await for (final entity in directory.list()) {
        if (entity is! File || !_fileName(entity).startsWith(prefix)) {
          continue;
        }
        final name = _fileName(entity);
        // 쓰다가 앱이 꺼지면 임시 파일이 남는다. 다시 로그인해 쓰는 중인 것은 둔다.
        final unfinished =
            name.endsWith('.pending') &&
            !_writers.keys.any((file) => name.startsWith('$file.'));
        if ((unfinished || name.endsWith('.json') && !newer.contains(name)) &&
            entity.existsSync()) {
          entity.deleteSync();
        }
      }
    } catch (_) {
      // Best-effort cleanup only.
    } finally {
      _cleanups.remove(newer);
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

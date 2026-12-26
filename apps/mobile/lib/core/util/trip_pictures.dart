import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

const _bucket = 'trip-assets';
final _fullAddress = RegExp(
  r'/object/(?:sign|public|authenticated)/trip-assets/([^?#]+)',
);
final _barePath = RegExp(r'^(?:trips|avatars|shopping|covers)/');

/// The path in our bucket that [value] names, whether it was stored as a path
/// or, by older versions, as a full address. Null for a Google or local picture.
String? tripPicturePath(String value) {
  final text = value.trim();
  if (_barePath.hasMatch(text)) return text.split(RegExp(r'[?#]')).first;
  final match = _fullAddress.firstMatch(text);
  if (match == null) return null;
  try {
    return Uri.decodeComponent(match[1]!);
  } on FormatException {
    return null;
  }
}

/// What may be written into the database: never a full address of ours.
String? storedPicture(String? value) =>
    value == null ? null : tripPicturePath(value) ?? value;

/// Hour long links. Paths asked for while one screen builds go in one call.
/// A link carries a token: it is never a cache key and never logged.
class PictureLinks {
  PictureLinks(this._sign, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static const life = Duration(hours: 1);
  static const _margin = Duration(minutes: 5);

  final Future<Map<String, String>> Function(List<String> paths, Duration life)
  _sign;
  final DateTime Function() _now;
  final _links = <String, ({String url, DateTime until})>{};
  var _waiting = <String, Completer<String>>{};

  // What was asked for before a sign-out or before leaving a trip is not handed
  // out or kept afterwards: each removal starts a new generation.
  int _account = 0;
  final _trips = <String, int>{};
  final _started = <String, String>{};

  /// The trip a path belongs to, null for a profile picture.
  static String? tripOf(String path) {
    final part = path.split('/');
    return part.length > 2 && (part[0] == 'trips' || part[0] == 'shopping')
        ? part[1]
        : null;
  }

  String _generation(String path) => '$_account/${_trips[tripOf(path)] ?? 0}';

  /// Call every time [path] is looked for, on disk or over the network: the
  /// viewer of now wants it, also when an older download of it is under way.
  void wanted(String path) => _started[path] = _generation(path);

  /// Completes when the pictures of the account before are off the device.
  Future<void> get settled => _removal;
  Future<void> _removal = Future.value();

  /// Downloads wait for [removal], so that it cannot take what they bring.
  void removing(Future<void> removal) =>
      _removal = Future.wait([_removal, removal.catchError((Object _) {})]);

  /// Whether what that download brings was removed in the meantime.
  bool stale(String path) =>
      _started[path] != null && _started[path] != _generation(path);

  Iterable<String> get startedPaths => _started.keys;

  Future<String> link(String path) async {
    final asked = _generation(path);
    final url = await _held(path);
    if (_generation(path) != asked) {
      throw StateError('pictures were removed');
    }
    return url;
  }

  Future<String> _held(String path) {
    final held = _links[path];
    if (held != null && held.until.difference(_now()) > _margin) {
      return Future.value(held.url);
    }
    if (_waiting.isEmpty) Timer(const Duration(milliseconds: 20), _flush);
    return (_waiting[path] ??= Completer<String>()).future;
  }

  void forget(String path) => _links.remove(path);

  void forgetTrip(String tripId) {
    _trips[tripId] = (_trips[tripId] ?? 0) + 1;
    _links.removeWhere((path, _) => tripOf(path) == tripId);
  }

  void clear() {
    _account++;
    _links.clear();
    final waiting = _waiting;
    _waiting = {};
    for (final waiter in waiting.values) {
      waiter.completeError(StateError('pictures were removed'));
    }
  }

  Future<void> _flush() async {
    final asked = _waiting;
    if (asked.isEmpty) return;
    _waiting = {};
    final generations = {for (final p in asked.keys) p: _generation(p)};
    final until = _now().add(life);
    try {
      final signed = await _sign(asked.keys.toList(), life);
      for (final entry in asked.entries) {
        final url = signed[entry.key];
        if (url == null || url.isEmpty) {
          entry.value.completeError(StateError('no link for a picture'));
        } else {
          if (_generation(entry.key) == generations[entry.key]) {
            _links[entry.key] = (url: url, until: until);
          }
          entry.value.complete(url);
        }
      }
    } catch (_) {
      for (final waiter in asked.values) {
        if (!waiter.isCompleted) {
          waiter.completeError(StateError('pictures could not be signed'));
        }
      }
    }
  }
}

/// Downloads a path through a fresh link. A refused link is replaced once.
class SignedFileService extends FileService {
  SignedFileService(this.links, {http.Client? client})
    : _http = HttpFileService(httpClient: client) {
    concurrentFetches = 30;
  }

  final PictureLinks links;
  final HttpFileService _http;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    await links.settled;
    links._started.putIfAbsent(url, () => links._generation(url));
    var response = await _fetch(url, headers);
    if (const {400, 401, 403}.contains(response.statusCode)) {
      // The refused answer is read away, or its connection stays open.
      await response.content.drain<void>();
      links.forget(url);
      response = await _fetch(url, headers);
    }
    // The whole picture is here before a file of it is made, so a broken
    // connection leaves no half file behind.
    final body = BytesBuilder(copy: false);
    try {
      await response.content.forEach(body.add);
    } on http.ClientException {
      throw _failed();
    }
    if (links.stale(url)) throw StateError('pictures were removed');
    return _Kept(response, body.takeBytes());
  }

  /// The original names the link, and with it the token.
  static http.ClientException _failed() =>
      http.ClientException('a picture could not be downloaded');

  Future<FileServiceResponse> _fetch(
    String path,
    Map<String, String>? headers,
  ) async {
    final link = await links.link(path);
    try {
      return await _http.get(link, headers: headers);
    } on http.ClientException {
      throw _failed();
    }
  }
}

/// A path never gets other bytes, so what was received stays good offline and
/// is not asked for again when the link's own cache time runs out.
class _Kept implements FileServiceResponse {
  _Kept(this._inner, this._body);
  final FileServiceResponse _inner;
  final Uint8List _body;

  @override
  Stream<List<int>> get content => Stream.value(_body);
  @override
  int? get contentLength => _body.length;
  @override
  String? get eTag => _inner.eTag;
  @override
  String get fileExtension => _inner.fileExtension;
  @override
  int get statusCode => _inner.statusCode;
  @override
  DateTime get validTill => DateTime.now().add(const Duration(days: 30));
}

/// flutter_cache_manager 3.4.1 forgets a record but leaves its file: it opens
/// the stored name as a path of its own. Every way a picture is recorded or
/// forgotten passes here, so the file goes with the record, and a download that
/// ends after its pictures were removed is not kept.
class _Records implements CacheInfoRepository {
  _Records(this._inner, this._files, this._links);

  final CacheInfoRepository _inner;
  final FileSystem _files;
  final PictureLinks _links;

  static String _path(String key) =>
      key.substring(key.indexOf('$_bucket/') + _bucket.length + 1);

  bool _stale(CacheObject object) => _links.stale(_path(object.key));

  Future<void> _delete(String name) async {
    final file = await _files.createFile(name);
    if (await file.exists()) await file.delete();
  }

  Future<void> _deleteFiles(Set<int> ids) async {
    for (final object in await _inner.getAllObjects()) {
      if (ids.contains(object.id)) await _delete(object.relativePath);
    }
  }

  @override
  Future<dynamic> updateOrInsert(CacheObject cacheObject) async {
    if (!_stale(cacheObject)) return _inner.updateOrInsert(cacheObject);
    await _delete(cacheObject.relativePath);
    return cacheObject;
  }

  @override
  Future<CacheObject> insert(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) async {
    if (!_stale(cacheObject)) {
      return _inner.insert(cacheObject, setTouchedToNow: setTouchedToNow);
    }
    await _delete(cacheObject.relativePath);
    return cacheObject;
  }

  @override
  Future<int> delete(int id) async {
    await _deleteFiles({id});
    return _inner.delete(id);
  }

  @override
  Future<int> deleteAll(Iterable<int> ids) async {
    final gone = ids.toSet();
    await _deleteFiles(gone);
    return _inner.deleteAll(gone);
  }

  @override
  Future<bool> exists() => _inner.exists();
  @override
  Future<bool> open() => _inner.open();
  @override
  Future<CacheObject?> get(String key) {
    _links.wanted(_path(key));
    return _inner.get(key);
  }

  @override
  Future<int> update(CacheObject cacheObject, {bool setTouchedToNow = true}) =>
      _inner.update(cacheObject, setTouchedToNow: setTouchedToNow);
  @override
  Future<List<CacheObject>> getAllObjects() => _inner.getAllObjects();
  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) =>
      _inner.getObjectsOverCapacity(capacity);
  @override
  Future<List<CacheObject>> getOldObjects(Duration maxAge) =>
      _inner.getOldObjects(maxAge);
  @override
  Future<bool> close() => _inner.close();
  @override
  Future<void> deleteDataFile() => _inner.deleteDataFile();
}

/// Avatars ask for a resized copy, which only an image cache manager makes.
class _PictureCache extends CacheManager with ImageCacheManager {
  _PictureCache(super.config);
}

/// Whose pictures are on the device: a user id, [nobody] once they were emptied
/// for nobody, null when nothing says.
class PictureOwner {
  PictureOwner(this.read, this.write);

  factory PictureOwner.memory([String? held]) =>
      PictureOwner(() async => held, (owner) async => held = owner);

  /// Written beside the pictures, so it goes wherever they go. Writing null
  /// takes the mark away; a new one appears whole or not at all.
  factory PictureOwner.inFolder(FileSystem folder) {
    mark() => folder.createFile('.owner');
    return PictureOwner(
      () async {
        final file = await mark();
        return await file.exists() ? file.readAsString() : null;
      },
      (owner) async {
        final file = await mark();
        if (await file.exists()) await file.delete();
        if (owner == null) return;
        final next = await folder.createFile('.owner.new');
        await next.writeAsString(owner, flush: true);
        await next.rename(file.path);
      },
    );
  }

  /// A word no user id can be, so that an empty file never means it.
  static const nobody = 'nobody';

  final Future<String?> Function() read;
  final Future<void> Function(String? owner) write;
}

/// The pictures of our bucket on this device, kept by bucket and path.
class TripPictures {
  TripPictures({
    required this.links,
    required this.cache,
    required this.keys,
    this.sweep,
    this.dropOld,
    PictureOwner? owner,
  }) : owner = owner ?? PictureOwner.memory();

  factory TripPictures.supabase(SupabaseClient Function() client) {
    final links = PictureLinks((paths, life) async {
      final signed = await client().storage
          .from(_bucket)
          .createSignedUrlsResult(paths, life.inSeconds);
      return {
        for (final s in signed.whereType<SignedUrlSuccess>())
          s.path: s.signedUrl,
      };
    });
    return TripPictures.over(links);
  }

  /// The pictures as files of this device. The arguments that have defaults
  /// are what a test replaces.
  factory TripPictures.over(
    PictureLinks links, {
    CacheInfoRepository? records,
    FileSystem? files,
    http.Client? client,
  }) {
    const name = 'tripPictures';
    final folder = files ?? IOFileSystem(name);
    final config = Config(
      name,
      repo: _Records(
        records ?? CacheObjectProvider(databaseName: name),
        folder,
        links,
      ),
      fileSystem: folder,
      fileService: SignedFileService(links, client: client),
    );
    return TripPictures(
      links: links,
      cache: _PictureCache(config),
      owner: PictureOwner.inFolder(folder),
      // Versions up to 1.0.5 kept the pictures in the library's own cache,
      // whose removal leaves the files: the folder goes as a whole.
      dropOld: () async {
        final old = IOFileSystem(DefaultCacheManager.key);
        final directory = (await old.createFile('.sweep')).parent;
        if (await directory.exists()) await directory.delete(recursive: true);
      },
      sweep: () async {
        // Files no record names: a half written one, or one an older build left.
        final directory = (await folder.createFile('.sweep')).parent;
        if (!await directory.exists()) return;
        await for (final file in directory.list()) {
          await file.delete(recursive: true);
        }
      },
      keys: () async {
        await config.repo.open();
        return [for (final o in await config.repo.getAllObjects()) o.key];
      },
    );
  }

  /// Set when the app starts. Null where there is no device to keep files on.
  static TripPictures? shared;

  final PictureLinks links;
  final BaseCacheManager cache;
  final Future<List<String>> Function() keys;
  final Future<void> Function()? sweep;
  final Future<void> Function()? dropOld;
  final PictureOwner owner;
  String? _account;

  static String cacheKey(String path) => '$_bucket/$path';

  /// Call with every session change. What one account could see is not left on
  /// the device for the next.
  Future<void> accountIs(String? userId) {
    final before = _account;
    _account = userId;
    if (userId != null && before == userId) return Future.value();
    links.clear();
    _forgetDecoded();
    // Downloads wait, and one change of hands ends before the next begins.
    final change = links.settled.then((_) => _handOver(userId));
    links.removing(change);
    return change;
  }

  /// The new owner is written only after the folder was emptied for it, so a
  /// start after the app quit half way empties again.
  Future<void> _handOver(String? userId) async {
    final held = await _heldBy();
    // The same account after a restart keeps its pictures.
    if (userId != null && held == userId) return;
    // From here the folder is nobody's in particular until it is written again.
    await _mark(null);
    // Without a viewer nothing may stay, also at a start that finds no session.
    if (userId == null || held != PictureOwner.nobody) {
      await cache.emptyCache();
      await sweep?.call();
    }
    if (held == null) await dropOld?.call();
    await _mark(userId ?? PictureOwner.nobody);
  }

  /// A mark that cannot be read, or that is empty, says nothing.
  Future<String?> _heldBy() async {
    try {
      final held = await owner.read();
      return held == null || held.isEmpty ? null : held;
    } catch (error) {
      debugPrint('Picture owner read failed: ${error.runtimeType}');
      return null;
    }
  }

  /// Pictures show without the mark; the next start then empties again.
  Future<void> _mark(String? held) async {
    try {
      await owner.write(held);
    } catch (error) {
      debugPrint('Picture owner write failed: ${error.runtimeType}');
    }
  }

  /// Drops the pictures of every trip that is not among [tripIds].
  Future<void> keepOnlyTrips(Set<String> tripIds) =>
      _drop((trip) => !tripIds.contains(trip));

  Future<void> dropTrip(String tripId) {
    links.forgetTrip(tripId);
    return _drop((trip) => trip == tripId);
  }

  /// For callers whose own work must not wait for, or fail with, the cache.
  void dropTripLater(String tripId) => _later(dropTrip(tripId));
  void keepOnlyTripsLater(Set<String> tripIds) =>
      _later(keepOnlyTrips(tripIds));
  void accountIsLater(String? userId) => _later(accountIs(userId));

  void _later(Future<void> work) => unawaited(
    work.catchError((Object error) {
      debugPrint('Picture cache cleanup failed: ${error.runtimeType}');
    }),
  );

  Future<void> _drop(bool Function(String tripId) gone) async {
    // Downloads under way have no record yet: their trips count too.
    for (final path in links.startedPaths.toList()) {
      final trip = PictureLinks.tripOf(path);
      if (trip != null && gone(trip)) links.forgetTrip(trip);
    }
    final forgotten = <String>{};
    var dropped = false;
    for (final key in await keys()) {
      final part = key.split('/');
      final trip = PictureLinks.tripOf(part.sublist(1).join('/'));
      if (trip == null || !gone(trip)) continue;
      links.forget(part.sublist(1).join('/'));
      await cache.removeFile(key);
      forgotten.add(trip);
      dropped = true;
    }
    // Removing looks the record up, which counts as wanting it: not this one.
    forgotten.forEach(links.forgetTrip);
    if (dropped) _forgetDecoded();
  }

  void _forgetDecoded() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }
}

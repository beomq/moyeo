import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:moyeo/data/models/trip_models.dart';

class LocalCacheHelper {
  // 로컬 캐시 파일 가져오기
  static Future<File> _getCacheFile(String tripId) async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/workspace_$tripId.json');
  }

  // 캐시 저장
  static Future<void> saveWorkspaceCache(String tripId, TripWorkspace workspace) async {
    try {
      final file = await _getCacheFile(tripId);
      final jsonStr = jsonEncode(workspace.toJson());
      await file.writeAsString(jsonStr);
    } catch (_) {
      // 캐시 저장 실패는 앱 동작을 방해하지 않아야 하므로 로그 생략
    }
  }

  // 캐시 로드
  static Future<TripWorkspace?> readWorkspaceCache(String tripId) async {
    try {
      final file = await _getCacheFile(tripId);
      if (!await file.exists()) {
        return null;
      }
      final jsonStr = await file.readAsString();
      final Map<String, dynamic> jsonMap = jsonDecode(jsonStr);
      return TripWorkspace.fromJson(jsonMap);
    } catch (_) {
      return null;
    }
  }

  // 캐시 삭제
  static Future<void> deleteWorkspaceCache(String tripId) async {
    try {
      final file = await _getCacheFile(tripId);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}

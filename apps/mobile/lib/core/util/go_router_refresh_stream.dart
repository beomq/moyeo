import 'dart:async';
import 'package:flutter/foundation.dart';

/// 스트림 이벤트를 [Listenable]로 변환해 GoRouter의 refreshListenable에 연결한다.
/// Supabase onAuthStateChange를 구독해 세션 변화 시 라우터 redirect를 재평가시킨다.
class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream<dynamic> stream) {
    notifyListeners();
    _subscription = stream.asBroadcastStream().listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _subscription;

  void refresh() => notifyListeners();

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

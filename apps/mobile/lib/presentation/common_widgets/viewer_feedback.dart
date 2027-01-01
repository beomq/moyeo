import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/providers/auth_provider.dart';

/// 요청을 보낸 화면은 닫혀도 같은 로그인 세션에만 결과를 알린다.
class ViewerFeedback {
  ViewerFeedback(BuildContext context)
    : scope = ProviderScope.containerOf(context, listen: false),
      _messenger = ScaffoldMessenger.of(context) {
    _viewer = scope.read(currentWorkspaceViewerProvider);
  }

  final ProviderContainer scope;
  final ScaffoldMessengerState _messenger;
  late final WorkspaceViewerIdentity? _viewer;

  bool get current => _messenger.mounted &&
      _viewer != null && scope.read(currentWorkspaceViewerProvider) == _viewer;

  void show(String message) {
    if (!current) return;
    // 앞선 안내 뒤에 대기하던 중 로그아웃할 수도 있다.
    var removed = false;
    _messenger.showSnackBar(SnackBar(
      content: Consumer(builder: (context, ref, _) {
        if (ref.watch(currentWorkspaceViewerProvider) == _viewer) {
          return Text(message);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && _messenger.mounted && !removed) {
            removed = true;
            _messenger.removeCurrentSnackBar();
          }
        });
        return const SizedBox.shrink();
      }),
    ));
  }
}

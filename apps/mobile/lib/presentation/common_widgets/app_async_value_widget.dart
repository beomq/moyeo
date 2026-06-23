import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';

/// 공통 AsyncValue 처리 위젯.
/// loading / error / empty / data 상태를 표준화한다.
class AppAsyncValueWidget<T> extends StatelessWidget {
  final AsyncValue<T> value;
  final Widget Function(T data) dataBuilder;
  final String? emptyMessage;
  final bool Function(T data)? isEmpty;
  final VoidCallback? onRetry;
  final String? loadingMessage;

  const AppAsyncValueWidget({
    super.key,
    required this.value,
    required this.dataBuilder,
    this.emptyMessage,
    this.isEmpty,
    this.onRetry,
    this.loadingMessage,
  });

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: (data) {
        if (isEmpty != null && isEmpty!(data)) {
          return AppEmptyState(
            icon: Icons.inbox_outlined,
            title: emptyMessage ?? '데이터가 없습니다.',
          );
        }
        return dataBuilder(data);
      },
      loading: () => Center(child: LoadingIndicator(message: loadingMessage)),
      error:
          (error, _) => AppErrorState(
            message: error.toString().replaceAll('Exception: ', ''),
            onRetry: onRetry,
          ),
    );
  }
}

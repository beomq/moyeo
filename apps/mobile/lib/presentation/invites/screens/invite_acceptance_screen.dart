import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';

abstract interface class InviteAcceptor {
  Future<Result<String, Exception>> accept(String token);
}

final class RepositoryInviteAcceptor implements InviteAcceptor {
  const RepositoryInviteAcceptor(this.ref);

  final Ref ref;

  @override
  Future<Result<String, Exception>> accept(String token) async {
    final result = await ref
        .read(tripRepositoryProvider)
        .acceptTripInvite(token);
    var accepted = false;
    result.when(success: (_) => accepted = true, failure: (_) {});
    if (accepted) {
      final cleared = await ref
          .read(pendingInviteStoreProvider)
          .clearIfMatches(token);
      cleared.when(
        success: (_) {},
        failure: (_) => debugPrint('Pending invite cleanup failed'),
      );
    }
    return result;
  }
}

final pendingInviteStoreProvider = Provider<PendingInviteStore>(
  (ref) => sl<PendingInviteStore>(),
);

final inviteAcceptorProvider = Provider<InviteAcceptor>(
  RepositoryInviteAcceptor.new,
);

final inviteAcceptanceProvider = FutureProvider.autoDispose
    .family<Result<String, Exception>, String>(
      (ref, token) => ref.watch(inviteAcceptorProvider).accept(token),
    );

class InviteAcceptanceScreen extends ConsumerWidget {
  const InviteAcceptanceScreen({super.key, required this.token});

  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final acceptance = ref.watch(inviteAcceptanceProvider(token));
    ref.listen(inviteAcceptanceProvider(token), (previous, next) {
      next.whenData(
        (result) => result.when(
          success: (tripId) {
            if (context.mounted) context.go('/trips/$tripId');
          },
          failure: (_) {},
        ),
      );
    });

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: SafeArea(
        child: acceptance.when(
          loading:
              () => const Center(
                child: LoadingIndicator(message: '초대를 확인하고 있어요...'),
              ),
          error:
              (error, stackTrace) => AppErrorState(
                message: '초대 링크를 확인하지 못했습니다.',
                onRetry: () => ref.invalidate(inviteAcceptanceProvider(token)),
              ),
          data:
              (result) => result.when(
                success:
                    (_) => const Center(
                      child: LoadingIndicator(message: '여행으로 이동하고 있어요...'),
                    ),
                failure:
                    (error) => AppErrorState(
                      message: error.toString().replaceAll('Exception: ', ''),
                      onRetry:
                          () => ref.invalidate(inviteAcceptanceProvider(token)),
                    ),
              ),
        ),
      ),
    );
  }
}

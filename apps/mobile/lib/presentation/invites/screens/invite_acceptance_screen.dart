import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/login_failure.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/invites/screens/invite_question.dart';

abstract interface class InviteAcceptor {
  Future<Result<String, Exception>> accept(String token, Session session);
}

final class RepositoryInviteAcceptor implements InviteAcceptor {
  const RepositoryInviteAcceptor(this.ref);

  final Ref ref;

  @override
  Future<Result<String, Exception>> accept(
    String token,
    Session session,
  ) async {
    final store = ref.read(pendingInviteStoreProvider);
    final result = await ref
        .read(tripRepositoryProvider)
        .acceptInviteLink(token, session);
    // A refused invite would be resumed on every launch; one that failed for
    // want of a network stays for the next try.
    var spent = false;
    result.when(
      success: (_) => spent = true,
      failure: (error) => spent = error is InviteRefusal,
    );
    if (spent) {
      final cleared = await store.clearIfMatches(token);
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

class InviteAcceptanceScreen extends ConsumerStatefulWidget {
  const InviteAcceptanceScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<InviteAcceptanceScreen> createState() =>
      _InviteAcceptanceScreenState();
}

class _InviteAcceptanceScreenState
    extends ConsumerState<InviteAcceptanceScreen> {
  late final String? _account;
  bool _changed = false;
  bool _busy = false;
  InvitePreview? _invite;
  Exception? _failure;

  Session? get _session => ref.read(authRepositoryProvider).currentSession;
  bool get _current =>
      mounted && !_changed && _account != null && _session?.user.id == _account;

  @override
  void initState() {
    super.initState();
    _account = _session?.user.id;
    ref.listenManual(authStateProvider, (_, next) {
      if (next.hasValue && next.value?.session?.user.id != _account) {
        setState(() => _changed = true);
      }
    });
    _load();
  }

  Future<void> _load() async {
    if (!_current || _busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    final result = await ref
        .read(tripRepositoryProvider)
        .previewTripInvite(widget.token);
    if (!_current) return;
    setState(() {
      _busy = false;
      result.when(
        success: (invite) => _invite = invite,
        failure: (error) => _failure = error,
      );
    });
    if (_failure is InviteRefusal) {
      await _forget();
    }
  }

  Future<void> _forget() async {
    final cleared = await ref
        .read(pendingInviteStoreProvider)
        .clearIfMatches(widget.token);
    cleared.when(
      success: (_) {},
      failure: (_) => debugPrint('Pending invite cleanup failed'),
    );
  }

  Future<void> _leave([String? tripId]) async {
    if (!_current || _busy) return;
    setState(() => _busy = true);
    await _forget();
    if (!mounted || !_current) return;
    setState(() => _busy = false);
    if (ModalRoute.isCurrentOf(context) == true) {
      context.go(tripId == null ? '/trips' : '/trips/$tripId');
    }
  }

  Future<void> _join() async {
    if (!_current || _busy) return;
    var session = _session;
    if (session == null) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    if (session.isExpired) {
      try {
        session = await ref
            .read(authRepositoryProvider)
            .refreshSession()
            .timeout(const Duration(seconds: 30));
      } on Exception catch (error) {
        if (_current) _joinFailed(error);
        return;
      }
      if (!mounted || !_current) return;
      if (session.user.id != _account) {
        setState(() => _changed = true);
        return;
      }
      if (ModalRoute.isCurrentOf(context) != true) {
        setState(() => _busy = false);
        return;
      }
    }
    final result = await ref
        .read(inviteAcceptorProvider)
        .accept(widget.token, session);
    if (!mounted || !_current) return;
    result.when(
      success: (tripId) {
        setState(() {
          _invite = _invite?.asMember(tripId);
          _busy = false;
        });
        if (ModalRoute.isCurrentOf(context) == true) {
          context.go('/trips/$tripId');
        }
      },
      failure: _joinFailed,
    );
  }

  void _joinFailed(Exception error) {
    setState(() {
      _busy = false;
      _failure = error;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.colors.background,
    body: WorkspaceContent(
      child: SafeArea(
        child: Center(child: SingleChildScrollView(child: _body())),
      ),
    ),
  );

  Widget _body() {
    final error = _failure;
    final invite = _invite;
    if (!_current || error is InviteRefusal) {
      return AppErrorState(
        message:
            !_current
                ? '로그인한 계정이 바뀌었어요.\n내 여행으로 간 뒤 받은 링크를 다시 눌러 주세요.'
                : switch (error) {
                  InviteRefusal.emailMismatch =>
                    '다른 이메일로 보낸 초대예요.\n초대받은 계정으로 로그인해 주세요.',
                  _ => '만료됐거나 더 쓸 수 없는 초대 링크예요.\n새 링크를 받아 주세요.',
                },
        retryLabel: '내 여행으로 가기',
        retryIcon: Icons.arrow_forward,
        onRetry: () => context.go('/trips'),
      );
    }
    if (invite != null) {
      final id = invite.memberTripId;
      return InviteQuestion(
        invite: invite,
        busy: _busy,
        onConfirm: id == null ? _join : () => _leave(id),
        onLater: _leave,
        error:
            error == null
                ? null
                : needsLogin(error)
                ? _login
                : '여행에 참여하지 못했어요.\n인터넷 연결을 확인하고 다시 시도해 주세요.',
      );
    }
    if (error == null) return const LoadingIndicator(message: '초대를 확인하고 있어요.');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppErrorState(
          message:
              needsLogin(error)
                  ? _login
                  : '초대를 확인하지 못했어요.\n인터넷 연결을 확인하고 다시 시도해 주세요.',
          onRetry: _load,
        ),
        const InviteExit(),
      ],
    );
  }
}

const _login = '로그인이 풀렸어요. 다시 로그인해 주세요.';

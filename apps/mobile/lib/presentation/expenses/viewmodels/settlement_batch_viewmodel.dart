import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart'
    show WorkspaceSection;
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

final _repository = Provider(
  (ref) => SettlementBatchRepository(ref.watch(settlementClientProvider)),
);

ExpenseAccess? checkedBatchAccess(
  ExpenseAccess? access,
  String? userId,
  String trip,
) {
  if (access == null ||
      userId != access.viewer.userId ||
      !access.read.current) {
    return null;
  }
  try {
    final s = access.read.snapshot;
    final active = s.batch;
    if (active != null &&
        (active.state == 'open' || active.state == 'partial') &&
        (active.expenseIds.length != active.expenseCount ||
            !active.live &&
                access.read.projection?.reasons.contains(
                      'batch_source_mismatch',
                    ) ==
                    true)) {
      return null;
    }
    if ([
      if (s.batch case final b?) b,
      ...s.batchHistory,
    ].any((b) => b.tripId != trip)) {
      return null;
    }
    // A malformed pending payload invalidates the whole action surface.
    if (s.pending == null) return null;
  } on FormatException {
    return null;
  }
  return access;
}

/// 지금 정산을 시작하거나 이어 갈 수 있을 만큼 확인됐는지. 떠난 사람을 빼고 정산할
/// 줄 아는 서버는 그것을 직접 말해 주므로 그 말만 따른다.
bool hasBatchWriteProof(ExpenseAccess a) {
  final snapshot = a.read.snapshot;
  if (snapshot.knowsLeavers) {
    return _freshRecords(a) &&
        (snapshot.batch != null || snapshot.start?.ready == true);
  }
  final pending = snapshot.pending;
  return a.read.current &&
      a.read.complete &&
      pending != null &&
      pending.expenseIds.length == pending.expenseCount &&
      a.read.snapshot.complete &&
      a.read.projection?.reasons.isEmpty == true;
}

bool _freshRecords(ExpenseAccess a) =>
    a.read.current && a.read.complete && a.read.snapshot.pending != null;

// Drop both subscriptions on session change, before the old modal rebuilds.
final batchSheetReadProvider = Provider.autoDispose.family<
  ({ExpenseAccess? access, bool loading}),
  (String, WorkspaceViewerIdentity)
>((ref, key) {
  final (trip, viewer) = key;
  if (ref.watch(currentWorkspaceViewerProvider) != viewer ||
      ref.watch(currentUserProvider)?.id != viewer.userId) {
    return (access: null, loading: false);
  }
  return (
    access: checkedBatchAccess(
      ref.watch(expenseAccessProvider(trip)),
      viewer.userId,
      trip,
    ),
    loading: ref.watch(settlementProvider(trip)).isLoading,
  );
});

final batchPreviewProvider = FutureProvider.autoDispose
    .family<BatchPreview?, String>((ref, trip) {
      final viewer = ref.watch(currentWorkspaceViewerProvider);
      if (viewer == null) return null;
      return ref.watch(batchSheetPreviewProvider((trip, viewer)).future);
    });

final batchSheetPreviewProvider = FutureProvider.autoDispose
    .family<BatchPreview?, (String, WorkspaceViewerIdentity)>((ref, key) {
      final (trip, _) = key;
      final a = ref.watch(batchSheetReadProvider(key)).access;
      if (a == null ||
          !hasBatchWriteProof(a) ||
          a.read.snapshot.batch != null ||
          ((a.read.snapshot.pending?.expenseCount ?? 0) == 0 &&
              (a.read.snapshot.complete || !a.read.snapshot.knowsLeavers))) {
        return null;
      }
      return ref.watch(_repository).preview(trip, a.read);
    });

typedef BatchIntent =
    ({
      BatchOperation operation,
      BatchPreview? preview,
      SettlementBatch? batch,
      BatchTransfer? transfer,
      String? reason,
    });

BatchCommand? _authorize(ExpenseAccess a, BatchIntent i) {
  // 끝난 정산을 취소하는 것은 새로 시작할 수 있는지와 상관없다.
  if (!(i.batch?.live == true ? _freshRecords(a) : hasBatchWriteProof(a))) {
    return null;
  }
  final s = a.read.snapshot;
  final owner = a.members[a.viewer.userId]?.role == 'owner';
  final b = i.batch, t = i.transfer, p = i.preview;
  late final String status;
  if (i.operation == BatchOperation.open) {
    if (!owner ||
        p == null ||
        !identical(a.read, p.read) ||
        !p.canOpen ||
        b != null ||
        t != null ||
        i.reason != null) {
      return null;
    }
    status = p.routes.isEmpty ? 'closed' : 'open';
  } else {
    if (b == null ||
        b.tripId != a.tripId ||
        b.reviewReason != null ||
        b.currency != s.baseCurrency ||
        b.exponent != s.exponent ||
        (!identical(b, s.batch) && !s.batchHistory.contains(b)) ||
        b.expenseIds.length != b.expenseCount ||
        p != null) {
      return null;
    }
    if (i.operation == BatchOperation.cancel) {
      if (!owner || !b.canCancel || t != null || i.reason != null) return null;
      status = b.transfers.any((x) => x.received) ? 'cancelling' : 'cancelled';
    } else if (i.operation == BatchOperation.finish) {
      if (!owner || !b.canFinish || t != null || i.reason != null) return null;
      status = 'closed';
    } else {
      if (t == null ||
          !identical(s.batch, b) ||
          !b.transfers.contains(t) ||
          t.toUserId != a.viewer.userId) {
        return null;
      }
      if (i.operation == BatchOperation.confirm) {
        if (!t.canConfirm ||
            !b.remainingTransfers.contains(t) ||
            i.reason != null) {
          return null;
        }
        status = b.remainingTransfers.length == 1 ? 'closed' : 'partial';
      } else {
        if (!t.canReverse ||
            !b.cancellationRequired ||
            !const {'mistaken', 'returned'}.contains(i.reason)) {
          return null;
        }
        status =
            b.transfers.any((x) => x != t && x.received && !x.reversed)
                ? 'cancelling'
                : 'cancelled';
      }
    }
  }
  return BatchCommand(
    operation: i.operation,
    tripId: a.tripId,
    revision: s.revision,
    viewerRevision: s.viewerRevision,
    status: status,
    ids: p?.ids ?? b!.expenseIds,
    batchId: b?.id,
    transferId: t?.id,
    version: b?.version ?? 0,
    reason: i.reason,
  );
}

typedef BatchActionState =
    ({bool busy, ExpenseWriteError? error, BatchCommand? retryOnly});

extension BatchActionGate on BatchActionState {
  bool allows(BatchIntent intent) {
    if (busy) return false;
    final previous = retryOnly;
    if (previous == null) return true;
    return previous.operation == intent.operation &&
        previous.batchId == intent.batch?.id &&
        previous.version == (intent.batch?.version ?? 0) &&
        previous.transferId == intent.transfer?.id &&
        previous.reason == intent.reason &&
        (previous.operation != BatchOperation.open ||
            (previous.revision == intent.preview?.read.snapshot.revision &&
                (previous.status == 'closed') ==
                    (intent.preview?.routes.isEmpty == true)));
  }
}

final settlementBatchProvider = NotifierProvider.autoDispose
    .family<SettlementBatchController, BatchActionState, String>(
      SettlementBatchController.new,
    );

class SettlementBatchController
    extends AutoDisposeFamilyNotifier<BatchActionState, String> {
  KeepAliveLink? _lease;
  int _generation = 0;

  @override
  BatchActionState build(String trip) {
    ref.watch(currentWorkspaceViewerProvider);
    _lease = null;
    ref.onDispose(() => _generation++);
    return (busy: false, error: null, retryOnly: null);
  }

  void prepareEntry() {
    if (state.busy || state.error != null || state.retryOnly != null) return;
    final read = ref.read(settlementProvider(arg)).asData?.value;
    final status = ref.read(workspaceReadStatusProvider(arg));
    if (read == null || !read.current || status.blocking.isNotEmpty) return;

    // Browsing publishes a page, not the workspace's expense grant. Ensure
    // reuses that same reader and only continues an unfinished cursor.
    const sections = {WorkspaceSection.members, WorkspaceSection.expenses};
    if (!status.loaded.containsAll(sections)) {
      unawaited(
        ref
            .read(currentUserTripWorkspaceProvider(arg).notifier)
            .ensureSections(sections),
      );
    }
    // A compatibility workspace can predate the paged reader. In that
    // case ensureSections skips expenses even with a cursor still open.
    if (!read.complete && status.loaded.contains(WorkspaceSection.expenses)) {
      unawaited(ref.read(settlementProvider(arg).notifier).loadAll());
    }
  }

  Future<void> reload() async {
    if (state.busy) return;
    final actor = ref.read(currentWorkspaceViewerProvider);
    if (actor == null || ref.read(currentUserProvider)?.id != actor.userId) {
      return;
    }
    final held = state.retryOnly;
    final generation = _generation;
    final lease = ref.keepAlive();
    state = (busy: true, error: state.error, retryOnly: held);
    try {
      ref.invalidate(batchSheetPreviewProvider((arg, actor)));
      await ref
          .read(currentUserTripWorkspaceProvider(arg).notifier)
          .refreshSections({...expenseSection, WorkspaceSection.members});
      if (_generation != generation ||
          ref.read(currentWorkspaceViewerProvider) != actor ||
          ref.read(currentUserProvider)?.id != actor.userId) {
        return;
      }
      final a = checkedBatchAccess(
        ref.read(expenseAccessProvider(arg)),
        actor.userId,
        arg,
      );
      if (a == null ||
          !(a.read.snapshot.knowsLeavers
              ? _freshRecords(a)
              : hasBatchWriteProof(a))) {
        return;
      }
      final snapshot = a.read.snapshot;
      final unchanged =
          held != null &&
          (held.operation == BatchOperation.open
              ? snapshot.revision == held.revision
              : [
                if (snapshot.batch case final b?) b,
                ...snapshot.batchHistory,
              ].any((b) => b.id == held.batchId && b.version == held.version));
      if (!unchanged) {
        state = (busy: false, error: null, retryOnly: null);
        _lease?.close();
        _lease = null;
      }
    } finally {
      if (_generation == generation && state.busy) {
        state = (busy: false, error: state.error, retryOnly: held);
      }
      lease.close();
    }
  }

  Future<void> submit(ExpenseAccess shown, BatchIntent intent) async {
    if (state.busy) return;
    final prior = state.retryOnly;
    final a = checkedBatchAccess(
      ref.read(expenseAccessProvider(arg)),
      ref.read(currentUserProvider)?.id,
      arg,
    );
    final candidate =
        a != null && a.viewer == shown.viewer && identical(a.read, shown.read)
            ? _authorize(a, intent)
            : null;
    if (candidate == null) {
      state = (busy: false, error: ExpenseWriteError.denied, retryOnly: prior);
      return;
    }
    if (!state.allows(intent) ||
        (prior != null && prior.status != candidate.status)) {
      state = (busy: false, error: ExpenseWriteError.unknown, retryOnly: prior);
      return;
    }
    final command = prior ?? candidate;
    _lease ??= ref.keepAlive();
    final generation = _generation;
    bool current() =>
        generation == _generation &&
        ref.read(currentWorkspaceViewerProvider) == shown.viewer &&
        ref.read(currentUserProvider)?.id == shown.viewer.userId;
    state = (busy: true, error: null, retryOnly: prior);
    try {
      await ref.read(_repository).execute(command);
      if (!current()) return;
      await ref
          .read(currentUserTripWorkspaceProvider(arg).notifier)
          .refreshSections(expenseSection, afterWrite: true);
      if (current()) state = (busy: false, error: null, retryOnly: null);
    } on ExpenseWriteError catch (error) {
      if (!current()) return;
      if (error != ExpenseWriteError.unknown) {
        await ref
            .read(currentUserTripWorkspaceProvider(arg).notifier)
            .refreshSections({...expenseSection, WorkspaceSection.members});
      }
      if (current()) {
        state = (
          busy: false,
          error: error,
          retryOnly: error == ExpenseWriteError.unknown ? command : null,
        );
      }
    } finally {
      if (generation == _generation) {
        if (state.retryOnly == null || !current()) {
          _lease?.close();
          _lease = null;
        }
        if (state.busy) state = (busy: false, error: null, retryOnly: null);
      }
    }
  }
}

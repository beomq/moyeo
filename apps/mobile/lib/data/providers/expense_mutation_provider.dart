import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

// Standalone, unauthenticated widget previews have no app bootstrap. They
// may render the local form, but never manufacture a writable session.
final expenseBackendProvider = Provider<bool>((ref) {
  try {
    ref.watch(settlementClientProvider);
    return true;
  } on StateError {
    return false;
  }
});

final expenseFormViewerProvider = Provider<WorkspaceViewerIdentity?>((ref) {
  try {
    return ref.watch(currentWorkspaceViewerProvider);
  } on StateError {
    if (ref.watch(expenseBackendProvider)) rethrow;
    return null;
  }
});

final expenseMutationRepositoryProvider = Provider(
  (ref) => ExpenseMutationRepository(ref.watch(settlementClientProvider)),
);

const expenseSection = {WorkspaceSection.expenses};

final expenseDecimalsProvider = FutureProvider.autoDispose
    .family<ExpenseDecimals, SettlementExpenseRow>((ref, row) {
      final access = ref.watch(expenseAccessProvider(row.expense.tripId));
      if (access == null || !access.ownsRow(row)) throw ExpenseWriteError.stale;
      final original = access.read.catalog[row.expense.currency];
      if (original == null) throw ExpenseWriteError.denied;
      return ref
          .watch(expenseMutationRepositoryProvider)
          .decimals(row, original.exponent, access.read.snapshot.exponent!);
    });

final keptClosureProvider = FutureProvider.autoDispose
    .family<bool, SettlementExpenseRow>((ref, row) async {
      final access = ref.watch(expenseAccessProvider(row.expense.tripId));
      if (access == null ||
          !access.ownsRow(row) ||
          row.settlementKind != SettlementKind.batch ||
          row.expense.paidBy != access.viewer.userId ||
          !row.isShared) {
        return false;
      }
      final kept = await ref
          .watch(expenseMutationRepositoryProvider)
          .wasKeptClosed(row);
      return kept && access.read.current;
    });

final expenseAccessProvider = Provider.autoDispose
    .family<ExpenseAccess?, String>((ref, tripId) {
      final viewer = ref.watch(currentWorkspaceViewerProvider);
      if (viewer == null) return null;
      final data = ref.watch(settlementProvider(tripId)).asData?.value;
      final status = ref.watch(workspaceReadStatusProvider(tripId));
      final workspace = ref
          .watch(currentUserTripWorkspaceProvider(tripId))
          .whenOrNull(success: (w) => w);
      if (data == null ||
          !data.current ||
          data.projection == null ||
          workspace == null ||
          workspace.trip.id != tripId ||
          workspace.trip.baseCurrency != data.snapshot.baseCurrency ||
          data.snapshot.exponent == null ||
          data.catalog[data.snapshot.baseCurrency]?.exponent !=
              data.snapshot.exponent ||
          !status.canWrite(WorkspaceSection.members) ||
          !status.canWrite(WorkspaceSection.expenses)) {
        return null;
      }
      final members = {
        for (final m in workspace.members)
          if (m.status == 'accepted') m.id: m,
      };
      if (!members.containsKey(viewer.userId)) return null;
      return ExpenseAccess._(
        viewer,
        workspace,
        Map.unmodifiable(members),
        data,
      );
    });

final class ExpenseAccess {
  ExpenseAccess._(this.viewer, this.workspace, this.members, this.read);
  final WorkspaceViewerIdentity viewer;
  final TripWorkspace workspace;
  final Map<String, TripMember> members;
  final SettlementRead read;
  String get tripId => workspace.trip.id;
  bool get editor =>
      read.current &&
      const {'owner', 'editor'}.contains(members[viewer.userId]?.role);

  bool ownsRow(SettlementExpenseRow row) =>
      read.current &&
      identical(read.byExpenseId[row.expense.id], row) &&
      row.expense.tripId == tripId;

  bool canReviewLedger(SettlementExpenseRow row) =>
      editor &&
      ownsRow(row) &&
      row.expense.visibility == ExpenseVisibility.trip &&
      row.expense.createdBy == viewer.userId &&
      (row.ledger == null || row.ledger!.fx.kind == FxKind.legacyUnknown) &&
      members.containsKey(row.expense.paidBy) &&
      row.participants.keys.every(members.containsKey);

  bool canEdit(SettlementExpenseRow row) =>
      editor &&
      ownsRow(row) &&
      row.reasons.every((reason) => reason == 'legacy') &&
      (row.ledger == null ||
          row.ledger!.fx.kind == FxKind.legacyUnknown ||
          (read.catalog.containsKey(row.expense.currency) &&
              row.ledger!.baseCurrency == read.snapshot.baseCurrency &&
              row.matchesDisplay(
                read.catalog[row.expense.currency]!.exponent,
                read.snapshot.exponent!,
              ))) &&
      row.expense.createdBy == viewer.userId &&
      members.containsKey(row.expense.paidBy) &&
      row.settlementKind != SettlementKind.batch &&
      const {'unsplit', 'unsettled'}.contains(row.expense.settlementStatus) &&
      row.shares.every(
        (s) =>
            members.containsKey(s.userId) &&
            (s.userId == row.expense.paidBy ||
                !s.isSettled && s.settledAt == null),
      );

  /// 금액과 나눈 돈이 맞지 않는 경비는 고칠 수도 확인할 수도 없어, 적은 사람이 지우고
  /// 새로 적는 길만 있다. 서버가 받는 것과 같은 조건이다.
  bool canDelete(SettlementExpenseRow row) =>
      canEdit(row) ||
      editor &&
          ownsRow(row) &&
          row.expense.visibility == ExpenseVisibility.trip &&
          row.expense.createdBy == viewer.userId &&
          row.reasons.isNotEmpty &&
          row.reasons.every(unfitReasons.contains) &&
          row.settlementKind != SettlementKind.batch &&
          const {
            'unsplit',
            'unsettled',
          }.contains(row.expense.settlementStatus) &&
          members.containsKey(row.expense.paidBy) &&
          row.participants.keys.every(members.containsKey) &&
          row.shares.every(
            (s) =>
                s.userId == row.expense.paidBy ||
                !s.isSettled && s.settledAt == null,
          );

  static const unfitReasons = {
    'legacy',
    'sum_mismatch',
    'missing_minor',
    'currency_mismatch',
  };

  bool canConfirmDirectReceipt(
    SettlementExpenseRow row,
    String target,
    bool received,
  ) =>
      ownsRow(row) &&
      read.complete &&
      read.snapshot.complete &&
      read.canConfirmDirectReceipt(row) &&
      row.expense.paidBy == viewer.userId &&
      target != viewer.userId &&
      members.containsKey(target) &&
      row.shares.any(
        (s) =>
            s.userId == target &&
            s.isSettled != received &&
            s.amountMinor != null &&
            s.amountMinor! > BigInt.zero,
      );

  bool canReviewClosure(SettlementExpenseRow row, {bool kept = false}) =>
      ownsRow(row) &&
      row.isShared &&
      row.expense.paidBy == viewer.userId &&
      (kept
          ? row.settlementKind == SettlementKind.batch
          : row.reasons.length == 1 &&
              row.reasons.single == 'ambiguous_status') &&
      row.shares.every((s) => members.containsKey(s.userId));

  Map<String, Object?> get versions => {
    'p_trip_id': tripId,
    'p_expected_revision': '${read.snapshot.revision}',
    'p_expected_viewer_revision': '${read.snapshot.viewerRevision}',
  };

  ExpenseCommand change(
    String expenseId,
    String command,
    Map<String, Object?> data,
  ) => ExpenseCommand(ExpenseOperation.change, tripId, {
    ...versions,
    'p_expense_id': expenseId,
    'p_command': command,
    'p_data': data,
  });

  ExpenseCommand review(
    String expenseId,
    String decision,
    Map<String, Object?> data,
  ) => ExpenseCommand(ExpenseOperation.review, tripId, {
    'p_trip_id': tripId,
    'p_expected_revision': '${read.snapshot.revision}',
    'p_expense_id': expenseId,
    'p_decision': decision,
    'p_data': data,
  });

  bool allows(ExpenseCommand command, {bool kept = false}) {
    if (!read.current || command.tripId != tripId) return false;
    final args = command.params;
    if (command.operation != ExpenseOperation.receipt &&
        args['p_trip_id'] != tripId) {
      return false;
    }
    if (!command.scalar &&
        args['p_expected_revision'] != '${read.snapshot.revision}') {
      return false;
    }
    if (args.containsKey('p_expected_viewer_revision') &&
        args['p_expected_viewer_revision'] !=
            '${read.snapshot.viewerRevision}') {
      return false;
    }
    final id = args['p_expense_id'];
    final row = read.byExpenseId[id];
    return switch (command.operation) {
      ExpenseOperation.receipt =>
        row != null &&
            canConfirmDirectReceipt(
              row,
              args['p_user_id'] as String,
              args['p_received'] as bool,
            ),
      ExpenseOperation.review =>
        row != null &&
            (args['p_decision'] == 'ledger'
                ? canReviewLedger(row)
                : canReviewClosure(
                  row,
                  kept: kept && args['p_decision'] == 'reopen',
                )),
      ExpenseOperation.change =>
        row != null &&
            (args['p_command'] == 'delete' ? canDelete(row) : canEdit(row)),
      ExpenseOperation.personal =>
        editor &&
            (id == null ||
                row != null &&
                    canEdit(row) &&
                    row.expense.visibility == ExpenseVisibility.private &&
                    row.expense.paidBy == viewer.userId),
      ExpenseOperation.create || ExpenseOperation.draft =>
        editor &&
            members.containsKey(args['p_paid_by']) &&
            (args['p_participant_ids'] as List).every(members.containsKey),
    };
  }
}

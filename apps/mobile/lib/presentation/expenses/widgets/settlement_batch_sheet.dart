import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart' show WorkspaceSection;
import 'package:moyeo/presentation/expenses/viewmodels/settlement_batch_viewmodel.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'settlement_member_labels.dart';

Future<void> showSettlementBatchSheet(
  BuildContext context, {
  required String tripId,
}) {
  final box = ProviderScope.containerOf(context, listen: false);
  final viewer = box.read(currentWorkspaceViewerProvider);
  if (viewer != null && box.read(currentUserProvider)?.id == viewer.userId) {
    box.read(settlementBatchProvider(tripId).notifier).prepareEntry();
  }
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final sheet = _BatchSheet(tripId: tripId, viewer: viewer);
      return identical(
            context
                .getInheritedWidgetOfExactType<UncontrolledProviderScope>()
                ?.container,
            box,
          )
          ? sheet
          : UncontrolledProviderScope(container: box, child: sheet);
    },
  );
}

class _BatchSheet extends ConsumerStatefulWidget {
  const _BatchSheet({required this.tripId, required this.viewer});
  final String tripId;
  final WorkspaceViewerIdentity? viewer;

  @override
  ConsumerState<_BatchSheet> createState() => _BatchSheetState();
}

class _BatchSheetState extends ConsumerState<_BatchSheet> {
  String get tripId => widget.tripId;
  WorkspaceViewerIdentity? get viewer => widget.viewer;
  ({String label, String detail, ExpenseAccess shown, BatchIntent intent})?
  confirmation;

  @override
  Widget build(BuildContext context) {
    final same =
        viewer != null &&
        ref.watch(currentWorkspaceViewerProvider) == viewer &&
        ref.watch(currentUserProvider)?.id == viewer!.userId;
    final parts = <Widget>[
      Text('묶음 정산', style: Theme.of(context).textTheme.titleLarge),
      const Text('실제 송금은 하지 않습니다. 주고받은 돈만 확인해 기록하세요.'),
    ];
    if (!same) {
      parts.add(const Text('현재 계정으로 다시 열어 주세요.'));
    } else {
      // Revoke controls at the workspace read barrier, even before the
      // replacement reader publishes its result.
      final status = ref.watch(workspaceReadStatusProvider(tripId));
      final read = ref.watch(batchSheetReadProvider((tripId, viewer!)));
      final a =
          status.canWrite(WorkspaceSection.expenses) &&
                  status.canWrite(WorkspaceSection.members)
              ? read.access
              : null;
      final action = ref.watch(settlementBatchProvider(tripId));
      final retry = TextButton(
        onPressed:
            action.busy
                ? null
                : ref.read(settlementBatchProvider(tripId).notifier).reload,
        child: const Text('정산 내역 다시 조회'),
      );
      if (action.error != null) {
        parts.add(Text(action.error!.message));
        if (a != null && confirmation == null) parts.add(retry);
      }
      if (action.retryOnly != null) {
        parts.add(
          const Text(
            '기록 결과가 확인되지 않았습니다. 같은 요청만 다시 시도할 수 있어요. 다시 조회해도 새 기록은 만들지 않습니다.',
          ),
        );
      }
      if (action.busy) parts.add(const LinearProgressIndicator());
      if (confirmation case final c?) {
        final valid =
            a != null &&
            hasBatchWriteProof(a) &&
            a.viewer == c.shown.viewer &&
            identical(a.read, c.shown.read) &&
            a.members[a.viewer.userId]?.role ==
                c.shown.members[a.viewer.userId]?.role;
        parts.add(
          Text(
            valid ? c.label : '정산 내역 변경',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        );
        parts.add(Text(valid ? c.detail : '최신 계정과 권한으로 다시 확인해 주세요.'));
        if (valid) {
          parts.add(
            FilledButton(
              onPressed:
                  !action.allows(c.intent)
                      ? null
                      : () {
                        setState(() => confirmation = null);
                        ref
                            .read(settlementBatchProvider(tripId).notifier)
                            .submit(c.shown, c.intent);
                      },
              child: const Text('확인하고 기록'),
            ),
          );
        }
        parts.add(
          TextButton(
            onPressed: () => setState(() => confirmation = null),
            child: const Text('돌아가기'),
          ),
        );
      } else if (read.loading) {
        parts.add(const Text('정산 내역을 읽고 있어요.'));
      } else if (a == null || !a.read.complete) {
        parts.addAll([const Text('전체 경비와 멤버를 확인해야 합니다.'), retry]);
      } else {
        try {
          parts.addAll(_details(context, ref, a, action, retry));
        } on FormatException {
          parts.addAll([const Text('잘못된 정산 내역입니다. 다시 조회해 주세요.'), retry]);
        }
      }
    }
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .84,
        child: ListView(
          key: ValueKey(confirmation != null),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          children: [
            for (final part in parts)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: part),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('닫기'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _details(
    BuildContext context,
    WidgetRef ref,
    ExpenseAccess a,
    BatchActionState action,
    Widget retry,
  ) {
    final s = a.read.snapshot;
    final b = s.batch, history = s.batchHistory, pending = s.pending;
    final trusted = hasBatchWriteProof(a);
    final member = SettlementMemberLabels.of(a.workspace).label;
    String expenses(List<String> ids) => ids
        .map((id) {
          final row = a.read.byExpenseId[id];
          return row != null && row.isShared ? row.expense.title : '이전 경비';
        })
        .join(', ');
    String route(
      String? from,
      String? to,
      BigInt amount,
      String code,
      int exponent,
    ) =>
        '${member(from)} → ${member(to)} · ${formatMinorAmount(amount, code, exponent)}';
    Widget button(
      String label,
      String detail,
      BatchOperation op, {
      BatchPreview? preview,
      SettlementBatch? batch,
      BatchTransfer? transfer,
      String? reason,
    }) {
      final BatchIntent intent = (
        operation: op,
        preview: preview,
        batch: batch,
        transfer: transfer,
        reason: reason,
      );
      return OutlinedButton(
        onPressed:
            !action.allows(intent)
                ? null
                : () {
                  setState(
                    () =>
                        confirmation = (
                          label: label,
                          detail: detail,
                          shown: a,
                          intent: intent,
                        ),
                  );
                },
        child: Text(label),
      );
    }

    final out = <Widget>[];
    if (!trusted) {
      out.addAll([const Text('마감 근거 확인 필요 · 전체 원장을 확인해 주세요.'), retry]);
    }
    if (pending != null) {
      out.add(
        Text(
          '새 지출 대기 ${pending.expenseCount}건 · '
          '${formatMinorAmount(pending.totalMinor, s.baseCurrency, s.exponent!)}',
        ),
      );
    }
    if (trusted && b == null && pending != null && pending.expenseCount > 0) {
      final response = ref.watch(batchSheetPreviewProvider((tripId, a.viewer)));
      final p = response.asData?.value;
      if (response.hasError) {
        out.addAll([const Text('미리보기를 확인하지 못했어요.'), retry]);
      } else if (p == null) {
        out.add(const Text('미리보기를 읽고 있어요.'));
      } else {
        final scope =
            '대상 경비 ${p.ids.length}건 · ${expenses(p.ids)}\n'
            '미결 지분 ${formatMinorAmount(pending.totalMinor, s.baseCurrency, s.exponent!)}';
        final routes = [
          for (final t in p.routes)
            route(
              t.fromUserId,
              t.toUserId,
              t.amountMinor,
              s.baseCurrency,
              s.exponent!,
            ),
        ];
        final explanation =
            routes.isEmpty
                ? '순액이 0입니다. 이체 없이 대상 경비를 마감합니다.'
                : routes.join('\n');
        out.addAll([Text(scope), Text(explanation)]);
        if (p.canOpen && a.members[a.viewer.userId]?.role == 'owner') {
          out.add(
            button(
              routes.isEmpty ? '이체 없이 마감' : '묶음 정산 시작',
              '$scope\n$explanation\n실제 송금은 하지 않습니다.',
              BatchOperation.open,
              preview: p,
            ),
          );
        }
      }
    } else if (trusted && b == null && history.isEmpty) {
      out.add(const Text('묶음으로 마감할 경비가 없습니다.'));
    }
    for (final batch in [if (b != null) b, ...history]) {
      final stateLabel = switch (batch.state) {
        'open' => '수령 대기',
        'partial' => '일부 수령',
        'closed' => '마감 완료',
        'cancelling' => '취소 동의 대기',
        'cancelled' => '취소 완료',
        _ => '확인 필요',
      };
      final scope =
          '대상 경비 ${batch.expenseCount}건 · ${expenses(batch.expenseIds)}';
      final allowed =
          trusted &&
          batch.tripId == a.tripId &&
          batch.reviewReason == null &&
          batch.expenseIds.length == batch.expenseCount;
      out.addAll([
        const Divider(),
        Text(
          '${identical(b, batch) ? '진행 중' : '이력'} · $stateLabel',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(scope),
      ]);
      if (batch.reviewReason != null) {
        out.add(const Text('멤버 또는 원장을 확인해야 합니다.'));
      }
      if (batch.transfers.isEmpty && batch.closedAt != null) {
        out.add(const Text('순액 0 · 이체 없이 마감'));
      }
      final payable = batch.remainingTransfers.toSet();
      for (final t in batch.transfers) {
        final line = route(
          t.fromUserId,
          t.toUserId,
          t.amountMinor,
          batch.currency,
          batch.exponent,
        );
        final progress =
            t.reversed
                ? '취소 동의 완료'
                : t.received
                ? '수령 확인됨'
                : payable.contains(t)
                ? '미수령'
                : '이체 지시 없음';
        out.add(Text('$line\n$progress'));
        if (!allowed || t.toUserId != a.viewer.userId) continue;
        if (t.canConfirm) {
          out.add(
            button(
              '내 수령 확인',
              '$line\n$scope\n실제로 받았을 때만 확인하세요.',
              BatchOperation.confirm,
              batch: batch,
              transfer: t,
            ),
          );
        }
        if (t.canReverse) {
          for (final reason in ['returned', 'mistaken']) {
            final label = reason == 'returned' ? '반환 완료 확인' : '수령 기록 착오 확인';
            out.add(
              button(
                label,
                '$line\n$scope\n모든 수령자가 동의하면 경비가 다시 정산 대상이 됩니다.',
                BatchOperation.reverse,
                batch: batch,
                transfer: t,
                reason: reason,
              ),
            );
          }
        }
      }
      if (allowed &&
          batch.canCancel &&
          a.members[a.viewer.userId]?.role == 'owner') {
        final amounts = batch.transfers
            .map(
              (t) => route(
                t.fromUserId,
                t.toUserId,
                t.amountMinor,
                batch.currency,
                batch.exponent,
              ),
            )
            .join('\n');
        out.add(
          button(
            '묶음 취소 요청',
            '$scope\n${amounts.isEmpty ? '${batch.currency} · 이체 없음' : amounts}\n'
                '받은 내역은 각 수령자의 반환 또는 착오 확인이 필요합니다. '
                '취소가 끝나면 지분을 다시 정산할 수 있습니다.',
            BatchOperation.cancel,
            batch: batch,
          ),
        );
      }
    }
    return out;
  }
}

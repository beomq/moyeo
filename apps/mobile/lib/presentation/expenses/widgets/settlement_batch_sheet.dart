import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart'
    show WorkspaceSection;
import 'package:moyeo/presentation/expenses/viewmodels/settlement_batch_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'settle_flow.dart';
import 'settlement_member_labels.dart';

String _amount(BigInt minor, String currency, int exponent) {
  final parts = MoneyMinor.format(minor, exponent: exponent).split('.');
  parts.first = CurrencyUtil.groupIntegerDigits(parts.first);
  return '${parts.join('.')}${currency == 'KRW' ? '원' : ' $currency'}';
}

String _expenseTitle(ExpenseAccess access, String id) {
  final row = access.read.byExpenseId[id];
  return row != null && row.isShared ? row.expense.title : '이전 경비';
}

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
    final parts = <Widget>[];
    var beforeRecording = false;
    final theme = Theme.of(context);
    final colors = context.colors;
    final accent =
        theme.brightness == Brightness.dark
            ? colors.primaryLight
            : colors.primary;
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
        child: const Text('정산 내역 다시 불러오기'),
      );
      if (action.error != null) {
        parts.add(Text(action.error!.message));
        if (a != null && confirmation == null) parts.add(retry);
      }
      if (action.retryOnly != null) {
        parts.add(
          const Text(
            '기록됐는지 확인하지 못했어요. 같은 요청만 다시 시도할 수 있어요. '
            '내역을 다시 불러와도 새 기록은 생기지 않아요.',
          ),
        );
      }
      if (action.busy) parts.add(const LinearProgressIndicator());
      if (confirmation case final c?) {
        final valid =
            a != null &&
            (c.intent.batch?.live == true || hasBatchWriteProof(a)) &&
            a.viewer == c.shown.viewer &&
            identical(a.read, c.shown.read) &&
            a.members[a.viewer.userId]?.role ==
                c.shown.members[a.viewer.userId]?.role;
        final preview = valid ? c.intent.preview : null;
        if (preview != null) {
          beforeRecording = true;
          parts.add(_Preview(preview, c.shown));
        } else {
          parts.add(
            Text(
              valid ? c.label : '다시 확인해 주세요',
              style: theme.textTheme.titleMedium,
            ),
          );
        }
        parts.add(
          Text(valid ? c.detail : '돌아가서 현재 계정과 권한으로 정산 내역을 다시 확인해 주세요.'),
        );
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
        parts.add(const Text('정산 내역을 불러오고 있어요.'));
      } else if (a == null || !a.read.complete) {
        parts.addAll([const Text('경비와 멤버 정보를 모두 불러와야 해요.'), retry]);
      } else {
        try {
          final (preview, details) = _details(context, ref, a, action, retry);
          if (preview != null) {
            beforeRecording = true;
            parts.add(_Preview(preview, a));
          }
          parts.addAll(details);
        } on FormatException {
          parts.addAll([const Text('정산 내역이 맞지 않아요. 다시 불러와 주세요.'), retry]);
        }
      }
    }
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .84,
        child: ListView(
          key: ValueKey(confirmation != null),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('묶음 정산', style: theme.textTheme.headlineMedium),
                ),
                if (beforeRecording)
                  Container(
                    padding: AppSpacing.chip,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .09),
                      borderRadius: AppDecorations.borderSmall,
                    ),
                    child: Text(
                      '기록 전',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: accent,
                      ),
                    ),
                  ),
              ],
            ),
            Gaps.h4,
            Text('여기서는 돈을 보내지 않아요.', style: theme.textTheme.bodySmall),
            Gaps.h16,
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

  (BatchPreview?, List<Widget>) _details(
    BuildContext context,
    WidgetRef ref,
    ExpenseAccess a,
    BatchActionState action,
    Widget retry,
  ) {
    final s = a.read.snapshot;
    final b = s.batch, history = s.batchHistory, pending = s.pending;
    final trusted = hasBatchWriteProof(a);
    final member = SettleNames(a).label;
    String expenses(List<String> ids) =>
        ids.map((id) => _expenseTitle(a, id)).join(', ');
    String route(
      String? from,
      String? to,
      BigInt amount,
      String code,
      int exponent,
    ) => '${member(from)} → ${member(to)} · ${_amount(amount, code, exponent)}';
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
    BatchPreview? preview;
    if (!trusted) {
      out.addAll([
        const Text('확인이 필요한 경비가 있어 지금은 기록할 수 없어요. 정산 화면에서 어느 경비인지 볼 수 있어요.'),
        retry,
      ]);
    }
    List<Widget> aside(String note) => [
      if (s.start?.leftOpen case final items? when items.isNotEmpty)
        LeftOpenMoney(
          access: a,
          items: items,
          money: (minor) => _amount(minor, s.baseCurrency, s.exponent!),
          note: note,
        ),
      ...leftOutNotes(context, a),
    ];
    if (trusted && b == null && pending != null && pending.expenseCount > 0) {
      final response = ref.watch(batchSheetPreviewProvider((tripId, a.viewer)));
      final p = response.asData?.value;
      if (response.hasError) {
        out.addAll([const Text('미리보기를 불러오지 못했어요.'), retry]);
      } else if (p == null) {
        out.add(
          Text(response.isLoading ? '미리보기를 불러오고 있어요.' : '남은 사람끼리 주고받을 돈이 없어요.'),
        );
        if (!response.isLoading) out.addAll(aside(LeftOpenMoney.after));
      } else {
        preview = p;
        out.addAll(aside(LeftOpenMoney.starting));
        if (p.canOpen && a.members[a.viewer.userId]?.role == 'owner') {
          out.add(
            button(
              p.routes.isEmpty ? '돈을 보내지 않고 정산 마치기' : '묶음 정산 시작',
              p.routes.isEmpty
                  ? '이 경비를 정산 완료로 기록해요.'
                  : '누가 누구에게 얼마를 보낼지 기록해요. 돈을 받은 사람만 받았다고 확인할 수 있어요.',
              BatchOperation.open,
              preview: p,
            ),
          );
        }
      }
    } else if (trusted && b == null && history.isEmpty) {
      out.add(const Text('묶어서 정산할 경비가 없어요.'));
    }
    // 떠난 사람이 있으면 이 합은 이번에 정산할 돈과 다르다.
    if (preview == null && pending != null && (s.complete || !s.knowsLeavers)) {
      out.add(
        Text(
          '아직 정산하지 않은 경비 ${pending.expenseCount}건 · '
          '각자 나눠 낼 돈의 합 ${_amount(pending.totalMinor, s.baseCurrency, s.exponent!)}',
        ),
      );
    }
    for (final batch in [if (b != null) b, ...history]) {
      final stateLabel = switch (batch.state) {
        'open' => '아직 받은 기록이 없어요',
        'partial' => '일부는 받았다고 기록했어요',
        'closed' => batch.finishedAt == null ? '정산 완료' : '마무리했어요',
        'cancelling' => '취소 동의를 기다려요',
        'cancelled' => '취소 완료',
        _ => '확인 필요',
      };
      final scope =
          '이 묶음의 경비 ${batch.expenseCount}건 · ${expenses(batch.expenseIds)}';
      final allowed =
          (batch.live || trusted) &&
          batch.tripId == a.tripId &&
          batch.reviewReason == null &&
          batch.expenseIds.length == batch.expenseCount;
      out.addAll([
        const Divider(),
        Text(
          '${identical(b, batch) ? '진행 중' : '지난 정산'} · $stateLabel',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(scope),
      ]);
      if (batch.reviewReason != null) {
        out.add(const Text('멤버나 경비 내역을 확인해 주세요.'));
      }
      if (batch.transfers.isEmpty && batch.closedAt != null) {
        out.add(const Text('주고받을 돈이 없어 정산을 마쳤어요.'));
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
                ? '취소에 동의했어요'
                : t.received
                ? '받았다고 기록했어요'
                : payable.contains(t)
                ? '아직 받은 기록이 없어요'
                : batch.finishedAt != null
                ? '따로 해결할 돈으로 남겼어요'
                : '지금은 보낼 돈이 아니에요';
        out.add(Text('$line\n$progress'));
        if (!allowed || t.toUserId != a.viewer.userId) continue;
        if (t.canConfirm) {
          out.add(
            button(
              '돈을 받았어요',
              '$line\n$scope\n실제로 돈을 받았을 때만 기록해 주세요. '
                  '이 기록만 따로 취소할 수 없고, 고치려면 여행장이 묶음 취소를 요청해야 해요.',
              BatchOperation.confirm,
              batch: batch,
              transfer: t,
            ),
          );
        }
        if (t.canReverse) {
          for (final reason in ['returned', 'mistaken']) {
            final label = reason == 'returned' ? '돈을 돌려줬어요' : '받았다고 잘못 기록했어요';
            out.add(
              button(
                label,
                '$line\n$scope\n취소에 동의한 뒤에는 되돌릴 수 없어요. '
                '받았다고 기록한 내역을 모두 확인하면 이 경비를 다시 정산할 수 있어요.',
                BatchOperation.reverse,
                batch: batch,
                transfer: t,
                reason: reason,
              ),
            );
          }
        }
      }
      if (batch.leftOpen.isNotEmpty) {
        out.add(
          LeftOpenMoney(
            access: a,
            items: batch.leftOpen,
            money: (minor) => _amount(minor, batch.currency, batch.exponent),
          ),
        );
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
        final notice =
            batch.transfers.any((t) => t.received)
                ? '취소 요청은 되돌릴 수 없어요. 받았다고 기록한 사람은 건마다 돈을 돌려줬거나 잘못 기록했다고 확인해야 해요. '
                    '취소가 끝나면 이 경비를 다시 정산할 수 있어요.'
                : '바로 취소돼요. 취소는 되돌릴 수 없지만 이 경비를 다시 정산할 수 있어요.';
        out.add(
          button(
            '묶음 취소 요청',
            '$scope\n${amounts.isEmpty ? '${batch.currency} · 주고받을 돈 없음' : amounts}\n$notice',
            BatchOperation.cancel,
            batch: batch,
          ),
        );
      }
    }
    return (preview, out);
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.preview, this.access);

  final BatchPreview preview;
  final ExpenseAccess access;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = context.colors;
    final accent =
        theme.brightness == Brightness.dark
            ? colors.primaryLight
            : colors.primary;
    final s = preview.read.snapshot;
    String money(BigInt value) => _amount(value, s.baseCurrency, s.exponent!);
    final member = SettlementMemberLabels.of(access.workspace).label;
    final me = access.viewer.userId;
    final incoming = preview.routes.where((r) => r.toUserId == me);
    final outgoing = preview.routes.where((r) => r.fromUserId == me);
    final others = preview.routes.where(
      (r) => r.fromUserId != me && r.toUserId != me,
    );
    final total = incoming.fold(BigInt.zero, (sum, r) => sum + r.amountMinor);

    Widget heading(String label) => Text(label, style: text.titleMedium);
    Widget line(String label, BigInt amount) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s10),
      child: _AmountLine(label, money(amount)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (incoming.isNotEmpty) ...[
          heading('나에게 돈을 줄 사람'),
          for (final r in incoming) ...[
            line(member(r.fromUserId), r.amountMinor),
            const Divider(),
          ],
          Gaps.h8,
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .09),
              borderRadius: AppDecorations.borderMedium,
            ),
            child: _AmountLine(
              '내가 받을 돈',
              money(total),
              labelStyle: text.titleMedium?.copyWith(color: accent),
              amountStyle: text.titleLarge?.copyWith(
                fontSize: 19,
                color: accent,
              ),
            ),
          ),
          Gaps.h16,
        ],
        if (outgoing.isNotEmpty) ...[
          heading('내가 보낼 돈'),
          for (final r in outgoing)
            line(
              '${member(r.fromUserId)} (나) → ${member(r.toUserId)}',
              r.amountMinor,
            ),
          Gaps.h8,
        ],
        if (others.isNotEmpty) ...[
          heading('다른 사람끼리 주고받을 돈'),
          for (final r in others)
            line(
              '${member(r.fromUserId)} → ${member(r.toUserId)}',
              r.amountMinor,
            ),
          Gaps.h8,
        ],
        if (preview.routes.isEmpty) ...[
          heading('서로 주고받을 돈이 없어요.'),
          const Text('돈을 보내지 않고 정산을 마쳐요.'),
          Gaps.h16,
        ],
        const Divider(),
        Gaps.h16,
        heading('이번에 정산할 경비 ${preview.ids.length}건'),
        Gaps.h8,
        _AmountLine(
          '각자 나눠 낼 돈의 합',
          money(s.pending!.totalMinor),
          labelStyle: text.bodySmall,
          amountStyle: text.bodySmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        Gaps.h8,
        const Divider(),
        for (var i = 0; i < preview.ids.length; i += 3) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = i; j < i + 3; j++)
                  Expanded(
                    child:
                        j < preview.ids.length
                            ? Padding(
                              padding: const EdgeInsets.only(
                                right: AppSpacing.s8,
                              ),
                              child: Text(
                                _expenseTitle(access, preview.ids[j]),
                                style: text.bodySmall,
                              ),
                            )
                            : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
          const Divider(),
        ],
      ],
    );
  }
}

class _AmountLine extends StatelessWidget {
  const _AmountLine(
    this.label,
    this.amount, {
    this.labelStyle,
    this.amountStyle,
  });

  final String label;
  final String amount;
  final TextStyle? labelStyle;
  final TextStyle? amountStyle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = Text(
      label,
      style:
          labelStyle ?? text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
    );
    final value = Text(
      amount,
      style: amountStyle ?? text.headlineSmall,
      textAlign: TextAlign.end,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: amount, style: value.style),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout();
        final room = constraints.maxWidth - painter.width - AppSpacing.s12;
        painter.dispose();
        if (room < MediaQuery.textScalerOf(context).scale(96)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [name, Gaps.h4, value],
          );
        }
        return Row(children: [Expanded(child: name), Gaps.w12, value]);
      },
    );
  }
}

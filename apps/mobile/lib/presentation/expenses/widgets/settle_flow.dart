import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/presentation/expenses/viewmodels/settlement_batch_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';

String settleMoney(BigInt minor, String currency, int exponent) {
  final parts = MoneyMinor.format(minor, exponent: exponent).split('.');
  parts.first = CurrencyUtil.groupIntegerDigits(parts.first);
  return '${parts.join('.')}${currency == 'KRW' ? '원' : ' $currency'}';
}

/// 누가 누구에게 얼마를 보내는지. 시작하기 전에는 미리보기, 그 뒤에는 기록이다.
typedef SettleLine =
    ({String from, String to, BigInt amount, BatchTransfer? record});

List<SettleLine> settleLines(SettlementBatch? batch, BatchPreview? preview) {
  if (batch == null) {
    return [
      for (final r in preview?.routes ?? const <SettlementMinorTransfer>[])
        (
          from: r.fromUserId,
          to: r.toUserId,
          amount: r.amountMinor,
          record: null,
        ),
    ];
  }
  return [
    for (final t in batch.transfers)
      if ((t.fromUserId, t.toUserId) case (final from?, final to?))
        (from: from, to: to, amount: t.amountMinor, record: t),
  ];
}

/// 멤버에게 그대로 보내는 글.
String settleMessage(ExpenseAccess access, List<SettleLine> lines) {
  final names = SettlementMemberLabels.of(access.workspace);
  final s = access.read.snapshot;
  return [
    '${access.workspace.trip.title} 정산이에요.',
    for (final line in lines)
      if (line.record?.received != true)
        '${names.label(line.from)} → ${names.label(line.to)} ${settleMoney(line.amount, s.baseCurrency, s.exponent!)}',
  ].join('\n');
}

Future<bool> _ask(
  BuildContext context,
  ExpenseAccess access,
  String title,
  String detail,
  String yes,
) async =>
    await showDialog<bool>(
      context: context,
      builder:
          (_) => UncontrolledProviderScope(
            container: ProviderScope.containerOf(context, listen: false),
            child: Consumer(
              builder: (context, ref, _) {
                // 창이 떠 있는 동안 계정이 바뀌면 앞사람의 확인을 받지 않는다.
                final same =
                    ref.watch(currentWorkspaceViewerProvider) == access.viewer;
                return AlertDialog(
                  title: Text(
                    same ? title : '현재 계정으로 다시 열어 주세요.',
                    style: AppTextStyles.titleMedium,
                  ),
                  content:
                      same
                          ? Text(detail, style: AppTextStyles.bodyMedium)
                          : null,
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(same ? '아직이에요' : '닫기'),
                    ),
                    if (same)
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(yes),
                      ),
                  ],
                );
              },
            ),
          ),
    ) ??
    false;

Future<void> startSettling(
  BuildContext context,
  WidgetRef ref,
  ExpenseAccess access,
  BatchPreview preview,
) async {
  final free = preview.routes.isEmpty;
  final yes = await _ask(
    context,
    access,
    free ? '주고받을 돈 없이 마칠까요?' : '이 금액으로 정산할까요?',
    free
        ? '경비 ${preview.ids.length}건을 정산이 끝난 것으로 남겨요.'
        : '경비 ${preview.ids.length}건을 묶어요. 돈은 각자 은행 앱에서 보내고, 받은 사람이 받았다고 눌러요.',
    free ? '정산 마치기' : '정산 시작',
  );
  if (!yes || !context.mounted) return;
  await ref
      .read(settlementBatchProvider(access.tripId).notifier)
      .submit(access, (
        operation: BatchOperation.open,
        preview: preview,
        batch: null,
        transfer: null,
        reason: null,
      ));
}

BatchIntent receiveIntent(SettlementBatch batch, BatchTransfer transfer) => (
  operation: BatchOperation.confirm,
  preview: null,
  batch: batch,
  transfer: transfer,
  reason: null,
);

Future<void> confirmReceived(
  BuildContext context,
  WidgetRef ref,
  ExpenseAccess access,
  SettlementBatch batch,
  BatchTransfer transfer,
) async {
  final who = SettlementMemberLabels.of(
    access.workspace,
  ).label(transfer.fromUserId);
  final yes = await _ask(
    context,
    access,
    '$who에게 ${settleMoney(transfer.amountMinor, batch.currency, batch.exponent)}을 받았나요?',
    '받았다고 누른 뒤에는 이것만 따로 되돌릴 수 없어요.',
    '받았어요',
  );
  if (!yes || !context.mounted) return;
  await ref
      .read(settlementBatchProvider(access.tripId).notifier)
      .submit(access, receiveIntent(batch, transfer));
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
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
/// 계정을 지운 사람은 `null`이다.
typedef SettleLine =
    ({String? from, String? to, BigInt amount, BatchTransfer? record});

/// 정산에 나오는 사람의 이름. 여행을 떠난 사람은 서버가 이름을 주지 않으므로, 여럿이면
/// 번호를 붙여 서로 다른 사람인 것만은 알린다.
class SettleNames {
  SettleNames(ExpenseAccess access)
    : _labels = SettlementMemberLabels.of(access.workspace) {
    final s = access.read.snapshot;
    final gone = <String>{
      for (final batch in [if (s.batch case final b?) b, ...s.batchHistory])
        for (final pair in [
          for (final t in batch.transfers) (t.fromUserId, t.toUserId),
          for (final l in batch.leftOpen) (l.fromUserId, l.toUserId),
        ])
          for (final id in [pair.$1, pair.$2])
            if (id != null && !_labels.contains(id)) id,
      for (final l in s.start?.leftOpen ?? const <LeftOpen>[])
        for (final id in [l.fromUserId, l.toUserId])
          if (id != null && !_labels.contains(id)) id,
    };
    _gone = gone.toList()..sort();
  }

  final SettlementMemberLabels _labels;
  late final List<String> _gone;

  String label(String? id) {
    if (id == null) return '탈퇴한 멤버';
    final at = _gone.indexOf(id);
    return at < 0 || _gone.length == 1
        ? _labels.label(id)
        : '${_labels.label(id)} (${at + 1})';
  }
}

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
      (from: t.fromUserId, to: t.toUserId, amount: t.amountMinor, record: t),
  ];
}

/// 지금 보내 달라고 할 수 있는 돈. 이미 받았거나, 마무리해 따로 해결하기로 했거나,
/// 보낼 사람이나 받을 사람이 여행에 없는 돈은 다시 묻지 않는다.
List<SettleLine> askable(SettlementBatch batch, List<SettleLine> lines) => [
  for (final line in lines)
    if (line.record case final t?
        when batch.remainingTransfers.contains(t) && t.fromHere && t.toHere)
      line,
];

/// 멤버에게 그대로 보내는 글.
String settleMessage(ExpenseAccess access, List<SettleLine> lines) {
  final names = SettleNames(access);
  final s = access.read.snapshot;
  return [
    '${access.workspace.trip.title} 정산이에요.',
    for (final line in lines)
      '${names.label(line.from)} → ${names.label(line.to)} ${settleMoney(line.amount, s.baseCurrency, s.exponent!)}',
  ].join('\n');
}

Future<bool> _ask(
  BuildContext context,
  ExpenseAccess access,
  String title,
  String detail,
  String yes, {
  String no = '돌아가기',
}) async =>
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
                      child: Text(same ? no : '닫기'),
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
        : '경비 ${preview.ids.length}건을 묶어요. 돈은 각자 은행 앱에서 보내고, 받은 사람이 받았다고 눌러요.'
            '${preview.leftOpen.isEmpty ? '' : '\n\n여행을 떠난 사람과의 돈은 따로 해결할 돈으로 적어 두고, 앱에서는 더 묻지 않아요.'}',
    free ? '정산 마치기' : '정산 시작',
    no: '아직이에요',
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
  final who = SettleNames(access).label(transfer.fromUserId);
  final yes = await _ask(
    context,
    access,
    '$who에게 ${settleMoney(transfer.amountMinor, batch.currency, batch.exponent)}을 받았나요?',
    '받았다고 누른 뒤에는 이것만 따로 되돌릴 수 없어요.',
    '받았어요',
    no: '아직이에요',
  );
  if (!yes || !context.mounted) return;
  await ref
      .read(settlementBatchProvider(access.tripId).notifier)
      .submit(access, receiveIntent(batch, transfer));
}

BatchIntent _ownerIntent(BatchOperation operation, SettlementBatch batch) => (
  operation: operation,
  preview: null,
  batch: batch,
  transfer: null,
  reason: null,
);

BatchIntent finishIntent(SettlementBatch batch) =>
    _ownerIntent(BatchOperation.finish, batch);
BatchIntent cancelIntent(SettlementBatch batch) =>
    _ownerIntent(BatchOperation.cancel, batch);

/// 여기서 마무리하면 따로 해결할 돈으로 남을 것: 아직 받지 않은 돈과 돌려준 돈.
List<LeftOpen> leftByFinishing(SettlementBatch batch) => [
  for (final t in batch.transfers)
    if (!t.received || t.reversed)
      (
        fromUserId: t.fromUserId,
        toUserId: t.toUserId,
        amountMinor: t.amountMinor,
      ),
];

Future<void> finishSettling(
  BuildContext context,
  WidgetRef ref,
  ExpenseAccess access,
  SettlementBatch batch,
) async {
  final names = SettleNames(access);
  final left = [
    for (final t in leftByFinishing(batch))
      '${names.label(t.fromUserId)} → ${names.label(t.toUserId)} ${settleMoney(t.amountMinor, batch.currency, batch.exponent)}',
  ];
  final yes = await _ask(
    context,
    access,
    '여기서 마무리할까요?',
    [
      if (left.isNotEmpty)
        '아래 돈은 따로 해결할 돈으로 적어 두고, 앱에서는 더 묻지 않아요.\n${left.join('\n')}',
      if (batch.cancellationRequired) '돌려주지 않은 돈은 받은 것으로 남아요.',
      '마무리한 뒤에는 되돌릴 수 없어요.',
    ].join('\n\n'),
    '마무리하기',
  );
  if (!yes || !context.mounted) return;
  await ref
      .read(settlementBatchProvider(access.tripId).notifier)
      .submit(access, finishIntent(batch));
}

Future<void> cancelSettling(
  BuildContext context,
  WidgetRef ref,
  ExpenseAccess access,
  SettlementBatch batch,
) async {
  final yes = await _ask(
    context,
    access,
    '정산을 취소할까요?',
    batch.transfers.any((t) => t.received)
        ? '받았다고 표시한 사람이 돈을 돌려줬다고 확인해야 취소가 끝나요. 취소하겠다고 한 것은 되돌릴 수 없어요.'
        : '바로 취소돼요. 이 경비는 다시 정산할 수 있어요.',
    '정산 취소하기',
  );
  if (!yes || !context.mounted) return;
  await ref
      .read(settlementBatchProvider(access.tripId).notifier)
      .submit(access, cancelIntent(batch));
}

/// 시작해도 들어가지 않는 경비와 그 까닭. 시작하기 전에만 알 수 있다.
List<Widget> leftOutNotes(BuildContext context, ExpenseAccess access) {
  final read = access.read;
  final start = read.snapshot.start;
  if (start == null) return const [];
  String named(List<String> titles) =>
      "'${titles.first}'${titles.length > 1 ? ' 외 ${titles.length - 1}건' : ''}";
  final old = [
    for (final id in start.notCounted)
      if (read.byExpenseId[id] case final row?) row.expense.title,
  ];
  final mine = [
    for (final draft in read.drafts)
      if (start.myDraftsNotCounted.contains(draft.id)) draft.title,
  ];
  return [
    for (final text in [
      if (old.isNotEmpty)
        '금액을 확인할 수 없어 넣지 않은 경비가 있어요: ${named(old)}. 여기서 주고받을 돈은 서로 정해 주세요.',
      if (start.draftsNotCounted > 0)
        '환율을 정하지 않은 경비 ${start.draftsNotCounted}건은 함께한 사람이 여행을 떠나 넣지 않았어요.'
            '${mine.isEmpty ? '' : ' 내가 적은 것: ${named(mine)}.'}',
    ])
      Padding(
        padding: const EdgeInsets.only(top: AppSpacing.s8),
        child: Text(
          text,
          style: AppTextStyles.bodySmall.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      ),
  ];
}

/// 따로 해결할 돈의 목록. 사람마다 한 줄이고, 계정을 지운 두 사람의 돈도 합치지 않는다.
class LeftOpenMoney extends StatelessWidget {
  const LeftOpenMoney({
    super.key,
    required this.access,
    required this.items,
    required this.money,
    this.note = after,
  });

  static const after = '앱에서는 더 묻지 않아요. 서로 연락해서 해결해 주세요.';
  static const starting =
      '여행을 떠난 사람과의 돈은 이 정산에 들어가지 않아요. 정산하면 이렇게 적어 두고, 앱에서는 더 묻지 않아요.';
  static const finishing = '여기서 마무리하면 이렇게 적어 두고, 앱에서는 더 묻지 않아요.';

  final ExpenseAccess access;
  final List<LeftOpen> items;

  /// 정산마다 기준 통화가 다를 수 있다.
  final String Function(BigInt minor) money;
  final String note;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final names = SettleNames(access);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.warningLight,
        borderRadius: AppDecorations.borderLarge,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              '따로 해결할 돈',
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            note,
            style: AppTextStyles.bodySmall.copyWith(color: colors.textPrimary),
          ),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: MergeSemantics(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(
                      '${names.label(item.fromUserId)} → ${names.label(item.toUserId)}',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      money(item.amountMinor),
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

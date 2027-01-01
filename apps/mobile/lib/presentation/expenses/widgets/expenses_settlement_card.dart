import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/open_shares.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';

import '../../common_widgets/app_card.dart';
import 'settle_flow.dart';
import 'settlement_member_labels.dart';

class _Board {
  _Board(SettlementRead read, String actor, String tripId, Set<String> members) {
    final p = read.projection;
    if (p == null) return;
    try {
      final snapshot = read.snapshot;
      final batch = snapshot.batch;
      final history = snapshot.batchHistory;
      final pending = snapshot.pending;
      if ((batch != null && batch.tripId != tripId) ||
          history.any((h) => h.tripId != tripId)) {
        return;
      }
      historyCount = history.length;
      pendingCount = pending?.expenseCount;
      if (batch != null && batch.cancellationRequired) {
        note = '묶음 취소 동의 진행 중 · 반환 내역을 확인하세요.';
        return;
      }
      // 떠난 사람을 빼고 정산할 줄 아는 서버는 할 수 있는 일을 직접 말해 준다.
      if (snapshot.knowsLeavers && !snapshot.complete) {
        _withoutLeavers(read, actor, members);
        return;
      }
      if (p.status == SettlementProjectionStatus.review) return;
      if (batch == null) {
        net = p.balances[actor]?.netMinor ?? BigInt.zero;
        routes = p.transfers!.where((t) => t.toUserId == actor || t.fromUserId == actor).toList();
        if (net == BigInt.zero) {
          note = pending == null ? '마감 여부는 수령 내역에서 확인하세요.'
              : pending.expenseCount > 0 ? '주고받을 돈 없음 · 정산하지 않은 몫 있음'
              : '새로 정산할 몫 없음';
        }
      } else {
        final mine = <SettlementMinorTransfer>[];
        var remaining = BigInt.zero;
        for (final t in batch.remainingTransfers) {
          if (t.toUserId != actor && t.fromUserId != actor) continue;
          mine.add((fromUserId: t.fromUserId!, toUserId: t.toUserId!, amountMinor: t.amountMinor));
          remaining += t.toUserId == actor ? t.amountMinor : -t.amountMinor;
        }
        if (remaining != (p.balances[actor]?.netMinor ?? BigInt.zero)) return;
        net = remaining;
        routes = mine;
        note = '진행 중 묶음 · 남은 이체만 표시';
      }
    } on FormatException {
      note = '묶음 정산 내역을 불러오지 못했어요. 다시 불러와 주세요.';
    }
  }

  void _withoutLeavers(SettlementRead read, String actor, Set<String> members) {
    final snapshot = read.snapshot;
    final batch = snapshot.batch, start = snapshot.start;
    if (batch != null && batch.reviewReason == null) {
      final mine = [
        for (final t in batch.remainingTransfers)
          if (t.toUserId == actor || t.fromUserId == actor) t,
      ];
      net = mine.fold<BigInt>(BigInt.zero,
        (sum, t) => t.toUserId == actor ? sum + t.amountMinor : sum - t.amountMinor);
    } else if (start != null && !start.ready) {
      note = '먼저 확인할 경비가 있어요.';
    } else if (start != null && read.complete) {
      // 떠난 사람과의 돈을 뺀 내 몫은 미리보기를 열어야 안다.
      final splittable = read.rows.any((row) =>
          row.isShared && row.batchId == null &&
          !start.notCounted.contains(row.expense.id) &&
          members.contains(row.expense.paidBy) &&
          row.shares.any((s) => s.userId != row.expense.paidBy &&
              !s.isSettled && members.contains(s.userId)));
      if (splittable) {
        note = '정산할 경비가 있어요.';
      } else if (start.leftOpen.isNotEmpty) {
        note = '여행을 떠난 사람과의 돈은 따로 해결해요.';
      } else {
        net = BigInt.zero;
      }
    }
  }

  BigInt? net;
  List<SettlementMinorTransfer> routes = const [];
  String? note;
  int? pendingCount, historyCount;
}

final _boardCache = Expando<_Board>();

String formatSettlementAmount(SettlementProjection p, BigInt v) =>
    p.baseCurrency == 'KRW' && p.exponent == 0
        ? CurrencyUtil.formatWon(v)
        : formatMinorAmount(v, p.baseCurrency, p.exponent!);

class ExpensesSettlementCard extends ConsumerWidget {
  const ExpensesSettlementCard({
    super.key,
    required this.workspace,
    required this.currencyComplete,
    VoidCallback? onSettleAll,
    this.onOpen,
    this.read,
  });

  final TripWorkspace workspace;
  final SettlementRead? read;
  final bool currencyComplete;
  final VoidCallback? onOpen;

  /// Who left is not readable any more, so the expense and the role in it say it.
  String _departureNote(SettlementRead data, String actor) {
    final here = {
      for (final m in workspace.members)
        if (m.status == 'accepted') m.id: m.role,
    };
    final stuck = [
      for (final share in openShares([for (final row in data.rows) row.expense]))
        if (!here.containsKey(share.expense.paidBy) ||
            !share.debtors.every(here.containsKey))
          share,
    ];
    final who = stuck.isEmpty
        ? '여행에서 나간 사람이 있어 정산이 멈췄어요.'
        : '${openShareNames(stuck)}'
            '${stuck.length > 1 ? '의 결제자나 분담자' : here.containsKey(stuck.first.expense.paidBy) ? ' 분담자' : ' 결제자'}'
            '가 여행에서 나가 정산이 멈췄어요.';
    final invites = here[actor] == 'owner' || here[actor] == 'editor';
    return '$who\n${invites ? '같은 계정으로 다시 초대해 주세요.' : '여행장에게 같은 계정으로 다시 초대해 달라고 해 주세요.'}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actor = ref.watch(currentUserProvider)?.id;
    final names = SettlementMemberLabels.of(workspace);
    final data = read;
    final current = data != null && data.current && actor != null &&
        names.contains(actor) &&
        ref.watch(currentWorkspaceViewerProvider)?.userId == actor;
    final p = current ? data.projection : null;
    final board = current && currencyComplete && workspace.trip.baseCurrency == p?.baseCurrency
        ? _boardCache[data] ??= _Board(data, actor, workspace.trip.id, {
            for (final m in workspace.members) if (m.status == 'accepted') m.id,
          }) : null;
    final net = board?.net;
    final known = net != null;
    final transfers = board?.routes ?? const <SettlementMinorTransfer>[];
    final stopped = p != null && !data!.snapshot.knowsLeavers && p.reasons.contains('departed')
        ? _departureNote(data, actor!) : null;
    final colors = context.colors;
    final accent = context.primaryTint.text;
    final dashboard = ref.watch(tripDashboardViewModelProvider(workspace.trip.id));
    final note = stopped ?? (known ? null : board?.note ?? '정산 내역을 확인해 주세요.');
    return AppCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
      onTap: current ? onOpen : null,
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(net == null ? '정산' : net.isNegative ? '내가 보낼 돈'
              : net > BigInt.zero ? '내가 받을 돈' : '주고받을 돈이 없어요',
            style: AppTextStyles.bodySmall.copyWith(
              fontWeight: FontWeight.w600, color: colors.textSecondary)),
          if (net != null && net != BigInt.zero)
            Text(settleMoney(net.abs(), p!.baseCurrency, p.exponent!),
              style: AppTextStyles.titleLarge.copyWith(color: colors.primary)),
          if (net != null && net != BigInt.zero && p!.baseCurrency != 'KRW')
            Text(ApproximateCurrencyDisplay.resolve(originalAmountMinor: net.abs(),
                originalExponent: p.exponent!, originalCurrency: p.baseCurrency,
                displayCurrency: 'KRW', ratesBaseCurrency: dashboard.userBaseCurrency,
                rates: dashboard.rates).label,
              style: AppTextStyles.bodySmall.copyWith(color: colors.textSecondary)),
          if (note != null) Text(note, style: AppTextStyles.bodySmall)
          else if (transfers.isNotEmpty)
            Text('${[for (final t in transfers) names.label(t.toUserId == actor ? t.fromUserId : t.toUserId)].join(', ')}${net!.isNegative ? '에게' : '에게서'}',
              style: AppTextStyles.bodySmall.copyWith(color: colors.textSecondary)),
          if (data?.snapshot.activeBatch != null && (board?.pendingCount ?? 0) > 0)
            Text('그 뒤에 적은 경비 ${board!.pendingCount}건',
              style: AppTextStyles.bodySmall.copyWith(color: colors.textSecondary)),
        ])),
        Text('정산하기', style: AppTextStyles.bodySmall.copyWith(
          fontWeight: FontWeight.w700, color: accent)),
        Icon(Icons.chevron_right, color: accent),
      ]),
    );
  }
}

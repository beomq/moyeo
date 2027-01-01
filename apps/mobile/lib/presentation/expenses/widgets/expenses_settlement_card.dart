import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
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
import 'package:moyeo/core/theme/press_mark.dart';

import 'settlement_member_labels.dart';

class _Board {
  _Board(SettlementRead read, String actor, String tripId) {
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
      note = '묶음 정산 내역을 불러오지 못했어요. 다시 시도해 주세요.';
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
        ? _boardCache[data] ??= _Board(data, actor, workspace.trip.id) : null;
    final net = board?.net;
    final known = net != null;
    final transfers = board?.routes ?? const <SettlementMinorTransfer>[];
    String amount(BigInt v) => formatSettlementAmount(p!, v);
    final stopped = p != null && p.reasons.contains('departed')
        ? _departureNote(data!, actor!) : null;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final caption = AppTextStyles.caption.copyWith(color: Colors.white);
    final dashboard = ref.watch(tripDashboardViewModelProvider(workspace.trip.id));
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark ? const [Color(0xFF1E3A8A), Color(0xFF172554)]
              : const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
          begin: Alignment.topLeft, end: Alignment.bottomRight,
        ),
        borderRadius: AppDecorations.borderXLarge,
        boxShadow: [BoxShadow(color: dark ? Colors.black.withValues(alpha: .4)
            : Colors.blue.withValues(alpha: .25), blurRadius: 16,
          offset: const Offset(0, 8))],
      ),
      padding: AppSpacing.all20,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${names.label(actor, fallback: '여행자')}님의 정산 현황', style: caption),
            DecoratedBox(decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .18),
              borderRadius: BorderRadius.circular(20)),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(known ? '경비 기록 확인됨' : '합계 확인 필요', style: caption))),
          ]),
        Gaps.h10,
        Text(net == null ? '정산 합계 확인 필요' :
          '${net.isNegative ? '보낼 금액' : net > BigInt.zero ? '받을 금액' : '주고받을 돈'}: ${amount(net.abs())}',
          style: AppTextStyles.titleLarge.copyWith(fontSize: 22,
            fontWeight: FontWeight.w700, color: Colors.white)),
        if (net != null && net != BigInt.zero && p!.baseCurrency != 'KRW')
          Text(ApproximateCurrencyDisplay.resolve(originalAmountMinor: net.abs(),
              originalExponent: p.exponent!, originalCurrency: p.baseCurrency,
              displayCurrency: 'KRW', ratesBaseCurrency: dashboard.userBaseCurrency,
              rates: dashboard.rates).label, style: caption),
        for (final t in transfers)
          if (t.toUserId == actor || t.fromUserId == actor) ...[
            Divider(color: Colors.white.withValues(alpha: .15), height: 16),
            Wrap(spacing: 12, children: [
              Text(t.toUserId == actor
                  ? 'From. ${names.label(t.fromUserId)} (받기)'
                  : 'To. ${names.label(t.toUserId)} (보내기)', style: caption),
              Text(amount(t.amountMinor), style: caption),
            ]),
          ],
        if (stopped != null)
          Text(stopped, style: caption)
        else if (!known)
          Text('이전 정산 또는 경비 기록 확인 필요', style: caption),
        if (board?.note case final note?) Text(note, style: caption),
        if ((board?.pendingCount ?? 0) > 0)
          Text('새 지출 대기 ${board!.pendingCount}건', style: caption),
        if ((board?.historyCount ?? 0) > 0)
          Text('묶음 이력 ${board!.historyCount}건', style: caption),
        if (current && onOpen != null) ...[
          Gaps.h16,
          SizedBox(width: double.infinity, child: ElevatedButton.icon(
            onPressed: () {
              if (data.current && ref.read(currentUserProvider)?.id == actor &&
                  ref.read(currentWorkspaceViewerProvider)?.userId == actor) {
                onOpen!();
              }
            }, icon: const Icon(Icons.receipt_long_outlined, size: 16),
            label: const Text('묶음 정산 · 수령 내역'),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.of(context).surface,
              foregroundColor: AppColors.of(context).primary,
              shape: RoundedRectangleBorder(borderRadius: AppDecorations.borderMedium)).withPressMark(context),
          )),
        ],
      ]),
    );
  }
}

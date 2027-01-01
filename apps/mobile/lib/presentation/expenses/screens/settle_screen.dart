import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart'
    show ExpenseWriteError;
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart'
    show WorkspaceSection;
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/expenses/viewmodels/settlement_batch_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/settle_flow.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_batch_sheet.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_blocker_list.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:share_plus/share_plus.dart';

/// 정산을 차례대로: 금액을 확인하고, 멤버에게 알리고, 받은 돈을 표시한다.
class SettleScreen extends ConsumerStatefulWidget {
  const SettleScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<SettleScreen> createState() => _SettleScreenState();
}

class _SettleScreenState extends ConsumerState<SettleScreen> {
  late final _viewer = ref.read(currentWorkspaceViewerProvider);

  /// 확인 창이나 공유 창이 떠 있는 동안 같은 단추를 또 누르지 못하게 한다.
  bool _open = false;
  String? _shareProblem;

  Future<void> _once(Future<void> Function() run) async {
    if (_open) return;
    _open = true;
    try {
      await run();
    } finally {
      _open = false;
    }
  }

  /// 보내기 직전에 다시 읽는다. 그사이 받았다고 표시된 돈까지 적어 보내면 이미
  /// 보낸 사람이 또 보낼 수 있다.
  Future<void> _share(String batchId, Rect? origin) => _once(() async {
    setState(() => _shareProblem = null);
    await ref.read(settlementBatchProvider(widget.tripId).notifier).reload();
    final viewer = _viewer;
    if (!mounted || viewer == null) return;
    final access =
        ref.read(batchSheetReadProvider((widget.tripId, viewer))).access;
    final status = ref.read(workspaceReadStatusProvider(widget.tripId));
    if (access == null ||
        !access.read.complete ||
        !status.canWrite(WorkspaceSection.expenses) ||
        !status.canWrite(WorkspaceSection.members)) {
      setState(() => _shareProblem = '지금 내역을 확인하지 못해 보내지 않았어요. 다시 시도해 주세요.');
      return;
    }
    final batch = access.read.snapshot.batch;
    // 그사이 취소됐거나 멤버가 떠난 정산, 새로 시작한 다른 정산의 돈은 보내 달라고
    // 하지 않는다.
    if (batch == null ||
        batch.id != batchId ||
        !_settling(batch) ||
        askable(batch, settleLines(batch, null)).isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('그사이 정산이 바뀌어 글을 보내지 않았어요.')));
      return;
    }
    final lines = askable(batch, settleLines(batch, null));
    if (lines.isEmpty) return;
    try {
      await Share.share(
        settleMessage(access, lines),
        // 아이패드는 창이 나올 자리를 알아야 한다.
        sharePositionOrigin: origin,
      );
    } on PlatformException {
      if (mounted) {
        setState(() => _shareProblem = '공유 창을 열지 못했어요. 잠시 후 다시 시도해 주세요.');
      }
    }
  });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(settlementBatchProvider(widget.tripId).notifier).prepareEntry();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // 내역을 다시 읽는 동안에도 붙들어 둔다. 놓으면 거절된 까닭까지 사라진다.
    final action = ref.watch(settlementBatchProvider(widget.tripId));
    final viewer = _viewer;
    final same =
        viewer != null && ref.watch(currentWorkspaceViewerProvider) == viewer;
    final access =
        same
            ? ref.watch(batchSheetReadProvider((widget.tripId, viewer))).access
            : null;
    final reading =
        same
            ? ref.watch(batchSheetPreviewProvider((widget.tripId, viewer)))
            : null;
    final preview = reading?.asData?.value;
    final failed = reading?.hasError == true;
    final loading =
        same &&
        !failed &&
        (ref.watch(batchSheetReadProvider((widget.tripId, viewer))).loading ||
            reading!.isLoading ||
            action.busy && access == null ||
            access != null && !access.read.complete);
    final snapshot = access?.read.snapshot;
    final batch = snapshot == null ? null : _shown(snapshot, preview);
    final lines = settleLines(batch, preview);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        scrolledUnderElevation: 0,
        title: Text('정산', style: AppTextStyles.appBarTitle(colors)),
        actions: [
          if (same)
            TextButton(onPressed: _openRecords, child: const Text('지난 정산')),
        ],
      ),
      body: switch ((access, loading)) {
        _ when !same => const _Notice('현재 계정으로 다시 열어 주세요.'),
        (_, true) => const Center(child: CircularProgressIndicator()),
        _ when batch != null && !_settling(batch) => _Notice(
          [
            if (action.error == ExpenseWriteError.stale)
              '그사이 정산이 바뀌어 방금 누른 것은 기록하지 않았어요.',
            batch.cancellationRequired
                ? '정산을 취소하고 있어요. 받은 돈을 돌려줬는지 확인해 주세요.'
                : '이 정산은 멤버나 경비를 먼저 확인해야 해요.',
          ].join('\n'),
          action: '정산 내역 보기',
          onAction: _openRecords,
          more: access == null ? const [] : _ownerSteps(context, access, batch),
        ),
        (final access?, _)
            when access.read.complete &&
                access.read.snapshot.batch == null &&
                !hasBatchWriteProof(access) =>
          ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            children: [SettlementBlockerList(access: access)],
          ),
        (final access?, _)
            when batch == null &&
                preview == null &&
                !failed &&
                (snapshot?.start?.leftOpen.isNotEmpty == true ||
                    leftOutNotes(context, access).isNotEmpty) =>
          ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            children: [
              Text(
                '남은 사람끼리 주고받을 돈이 없어요',
                style: AppTextStyles.titleLarge.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              if (snapshot!.start!.leftOpen case final items
                  when items.isNotEmpty) ...[
                Gaps.h16,
                LeftOpenMoney(
                  access: access,
                  items: items,
                  money: _money(snapshot.baseCurrency, snapshot.exponent!),
                ),
              ],
              ...leftOutNotes(context, access),
            ],
          ),
        (final access?, _) when batch != null || preview != null => _body(
          context,
          access,
          lines,
        ),
        (final access?, _)
            when access.read.complete &&
                !failed &&
                (!_waiting(access) || access.read.snapshot.knowsLeavers) =>
          AppEmptyState(
            icon: Icons.account_balance_wallet_outlined,
            title: '정산할 경비가 없어요',
            subtitle: '함께 쓴 경비를 적으면 여기서 나눠 드려요.',
          ),
        _ => AppErrorState(
          message: '정산 내역을 불러오지 못했어요.',
          onRetry:
              () =>
                  ref
                      .read(settlementBatchProvider(widget.tripId).notifier)
                      .reload(),
        ),
      },
    );
  }

  void _openRecords() =>
      showSettlementBatchSheet(context, tripId: widget.tripId);

  static bool _settling(SettlementBatch batch) =>
      batch.reviewReason == null &&
      const {'open', 'partial', 'closed'}.contains(batch.state);

  static bool _waiting(ExpenseAccess access) =>
      (access.read.snapshot.pending?.expenseCount ?? 0) > 0;

  /// 진행 중인 정산. 없으면 새로 나눌 경비가 먼저고, 그것도 없을 때 지난 정산이다.
  static SettlementBatch? _shown(SettlementSnapshot s, BatchPreview? preview) =>
      s.batch ??
      (preview != null ||
              s.start?.leftOpen.isNotEmpty == true ||
              // 누가 떠난 여행에서는 미리보기만이 나눌 것이 있는지 안다.
              (s.complete || !s.knowsLeavers) &&
                  (s.pending?.expenseCount ?? 0) > 0
          ? null
          : s.batchHistory.where((b) => b.state == 'closed').firstOrNull);

  static String Function(BigInt) _money(String currency, int exponent) =>
      (minor) => settleMoney(minor, currency, exponent);

  /// 여행장만 하는 일. 무엇을 할 수 있는지는 서버가 정산마다 말해 준다.
  List<Widget> _ownerSteps(
    BuildContext context,
    ExpenseAccess access,
    SettlementBatch batch,
  ) {
    final action = ref.watch(settlementBatchProvider(widget.tripId));
    final active = identical(access.read.snapshot.batch, batch);
    final gone = batch.transfers.any((t) => !t.fromHere || !t.toHere);
    // 모두 남아 있으면 하던 대로 이어 간다. 취소는 지난 정산에서 한다.
    if (!active || !(gone || batch.canFinish) || !hasBatchWriteProof(access)) {
      return const [];
    }
    final small = AppTextStyles.bodySmall.copyWith(
      color: context.colors.textSecondary,
    );
    return [
      if (batch.canFinish) ...[
        Gaps.h16,
        Text(
          batch.cancellationRequired
              ? '돌려줬다는 답이 오지 않아도 여기서 마무리할 수 있어요.'
              : '여행을 떠난 사람이 있어요. 다 받지 못했어도 여기서 마무리할 수 있어요.',
          textAlign: TextAlign.center,
          style: small,
        ),
        if (leftByFinishing(batch) case final items when items.isNotEmpty) ...[
          Gaps.h8,
          LeftOpenMoney(
            access: access,
            items: items,
            money: _money(batch.currency, batch.exponent),
            note: LeftOpenMoney.finishing,
          ),
        ],
        Gaps.h8,
        CustomButton.outlined(
          text: '여기서 마무리',
          enabled: action.allows(finishIntent(batch)),
          onPressed:
              () => _once(() => finishSettling(context, ref, access, batch)),
        ),
      ],
      if (batch.canCancel) ...[
        if (!batch.canFinish) ...[
          Gaps.h16,
          Text(
            '여행을 떠난 사람이 있어요. 이 정산을 취소하면 남은 사람끼리 다시 정산할 수 있어요.',
            textAlign: TextAlign.center,
            style: small,
          ),
        ],
        TextButton(
          onPressed:
              action.allows(cancelIntent(batch))
                  ? () =>
                      _once(() => cancelSettling(context, ref, access, batch))
                  : null,
          child: const Text('정산 취소하기'),
        ),
      ],
    ];
  }

  Widget _body(
    BuildContext context,
    ExpenseAccess access,
    List<SettleLine> lines,
  ) {
    final colors = context.colors;
    final s = access.read.snapshot;
    final preview =
        ref
            .watch(batchSheetPreviewProvider((widget.tripId, access.viewer)))
            .asData
            ?.value;
    final batch = _shown(s, preview);
    final action = ref.watch(settlementBatchProvider(widget.tripId));
    final names = SettleNames(access);
    final me = access.viewer.userId;
    final money = _money(
      batch?.currency ?? s.baseCurrency,
      batch?.exponent ?? s.exponent!,
    );
    final started = batch != null;
    // 마무리한 정산에서 받지 못한 돈은 따로 해결하기로 한 것이라 남은 돈이 아니다.
    final left = [
      for (final line in lines)
        if (batch == null || batch.remainingTransfers.contains(line.record))
          line,
    ];
    final ask = batch == null ? const <SettleLine>[] : askable(batch, lines);
    final leftOpen = batch?.leftOpen ?? preview?.leftOpen ?? const <LeftOpen>[];
    final done = started && left.isEmpty;
    final mine = left.fold(
      BigInt.zero,
      (sum, l) =>
          l.to == me
              ? sum + l.amount
              : l.from == me
              ? sum - l.amount
              : sum,
    );
    final small = AppTextStyles.bodySmall.copyWith(color: colors.textSecondary);

    final roomy =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) >=
        340;
    Widget person(String? id) => AppAvatar(
      name: names.label(id),
      avatarUrl: access.members[id]?.avatarUrl,
      radius: 18,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
      children: [
        if (action.error case final error?) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              action.retryOnly == null
                  ? error == ExpenseWriteError.stale
                      ? '다른 사람이 먼저 바꿔서 방금 누른 것은 기록하지 않았어요. 새로 불러온 내역을 확인하고 다시 눌러 주세요.'
                      : error.message
                  : '기록됐는지 확인하지 못했어요. 다시 확인하거나 같은 버튼을 다시 눌러도 두 번 기록되지 않아요.',
              style: AppTextStyles.bodySmall.copyWith(color: colors.danger),
            ),
          ),
          Gaps.h8,
          CustomButton.outlined(
            text: '다시 확인하기',
            size: ButtonSize.medium,
            enabled: !action.busy,
            onPressed:
                ref
                    .read(settlementBatchProvider(widget.tripId).notifier)
                    .reload,
          ),
          Gaps.h20,
        ],
        if (s.batch != null && !hasBatchWriteProof(access)) ...[
          SettlementBlockerList(access: access, receiving: true),
          Gaps.h24,
        ],
        Text(
          done && batch.finishedAt != null
              ? '정산을 마무리했어요'
              : done
              ? '정산이 끝났어요'
              : mine.isNegative
              ? '내가 보낼 돈'
              : mine == BigInt.zero
              ? '나는 주고받을 돈이 없어요'
              : '내가 받을 돈',
          style:
              done
                  ? AppTextStyles.titleLarge.copyWith(color: colors.textPrimary)
                  : AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
        ),
        if (!done && mine != BigInt.zero)
          Text(
            money(mine.abs()),
            style: AppTextStyles.titleLarge.copyWith(
              fontSize: 34,
              color: colors.primary,
            ),
          ),
        Gaps.h24,
        if (started && leftOpen.isNotEmpty) ...[
          LeftOpenMoney(access: access, items: leftOpen, money: money),
          Gaps.h24,
        ],
        if (started)
          if (leftOutNotes(context, access) case final out
              when out.isNotEmpty) ...[
            ...out,
            Gaps.h24,
          ],
        _Step(
          number: 1,
          title: '금액 확인',
          done: started,
          now: !started,
          children: [
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.s6),
                child: Row(
                  children: [
                    person(line.from),
                    // 글자가 크거나 좁은 화면에서는 얼굴 하나를 줄여 이름을 살린다.
                    if (roomy) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(
                          Icons.arrow_forward,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                      ),
                      person(line.to),
                    ],
                    Gaps.w10,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            names.label(line.from),
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${names.label(line.to)}에게',
                            style: small.copyWith(fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Gaps.w8,
                    Text(
                      money(line.amount),
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            Gaps.h4,
            Text(
              '함께 쓴 경비 ${batch?.expenseCount ?? preview?.ids.length ?? 0}건을 나눈 금액이에요.',
              style: small,
            ),
            if (batch != null && _waiting(access))
              Text(
                '그 뒤에 적은 경비 ${s.pending!.expenseCount}건은 이 정산이 끝나면 나눌 수 있어요.',
                style: small,
              ),
            if (!started) ...leftOutNotes(context, access),
            if (!started && preview != null) ...[
              Gaps.h12,
              if (leftOpen.isNotEmpty) ...[
                LeftOpenMoney(
                  access: access,
                  items: leftOpen,
                  money: money,
                  note: LeftOpenMoney.starting,
                ),
                Gaps.h12,
              ],
              if (preview.canOpen)
                CustomButton(
                  text: lines.isEmpty ? '주고받을 돈 없이 마치기' : '이 금액으로 정산하기',
                  isLoading: action.busy,
                  onPressed:
                      () => _once(
                        () => startSettling(context, ref, access, preview),
                      ),
                )
              else
                Text('정산은 여행장이 시작할 수 있어요.', style: small),
            ],
          ],
        ),
        _Step(
          number: 2,
          title: '멤버에게 알리기',
          done: done,
          now: started && !done,
          children: [
            if (started && !done && ask.isEmpty)
              Text('남은 돈의 보낼 사람이나 받을 사람이 여행을 떠나 보낼 글이 없어요.', style: small)
            else if (started && !done) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: .1),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(4),
                      topRight: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(16),
                    ),
                  ),
                  child: Text(
                    settleMessage(access, ask),
                    style: AppTextStyles.bodySmall.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              Gaps.h12,
              Builder(
                builder:
                    (context) => CustomButton(
                      text: '이 글 보내기',
                      icon: Icons.ios_share,
                      // 방금 받은 돈이 기록됐는지 모르면, 그 돈을 또 달라고
                      // 하지 않도록 확인한 뒤에 보낸다.
                      enabled: !action.busy && action.retryOnly == null,
                      onPressed: () {
                        final box = context.findRenderObject() as RenderBox?;
                        _share(
                          batch.id,
                          box == null
                              ? null
                              : box.localToGlobal(Offset.zero) & box.size,
                        );
                      },
                    ),
              ),
              if (_shareProblem case final problem?) ...[
                Gaps.h8,
                Semantics(
                  liveRegion: true,
                  child: Text(
                    problem,
                    style: small.copyWith(color: colors.danger),
                  ),
                ),
              ],
            ] else if (!started)
              Text('금액을 정하면 멤버에게 보낼 글을 만들어 드려요.', style: small),
          ],
        ),
        _Step(
          number: 3,
          title: '받은 돈 표시',
          done: done,
          now: false,
          last: true,
          children: [
            if (!started)
              Text('돈이 들어오면 여기서 받았다고 눌러요.', style: small)
            else
              for (final line in lines)
                if (line.to == me || line.from == me)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Row(
                      children: [
                        if (roomy) ...[
                          person(line.to == me ? line.from : line.to),
                          Gaps.w10,
                        ],
                        Expanded(
                          child: Text(
                            '${names.label(line.to == me ? line.from : line.to)} ${money(line.amount)}',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (line.record?.received == true) ...[
                          Icon(
                            Icons.check_circle,
                            size: 20,
                            color: colors.success,
                          ),
                          Gaps.w4,
                          Text('받았어요', style: small),
                        ] else if (line.record case final t? when t.canConfirm)
                          OutlinedButton(
                            onPressed:
                                !hasBatchWriteProof(access) ||
                                        !action.allows(receiveIntent(batch, t))
                                    ? null
                                    : () => _once(
                                      () => confirmReceived(
                                        context,
                                        ref,
                                        access,
                                        batch,
                                        t,
                                      ),
                                    ),
                            child: Text(
                              '받았어요',
                              semanticsLabel:
                                  '${names.label(line.from)}에게 ${money(line.amount)} 받았어요',
                            ),
                          )
                        else
                          Flexible(
                            child: Text(
                              line.record?.reversed == true
                                  ? '돌려줬어요'
                                  : done
                                  ? '따로 해결해요'
                                  : line.from == me &&
                                      line.record?.toHere == false
                                  ? '받을 사람이 떠났어요'
                                  : '아직이에요',
                              textAlign: TextAlign.end,
                              style: small,
                            ),
                          ),
                      ],
                    ),
                  ),
          ],
        ),
        if (batch != null) ..._ownerSteps(context, access, batch),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.action, this.onAction, this.more = const []});

  final String text;
  final String? action;
  final VoidCallback? onAction;
  final List<Widget> more;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: AppSpacing.all24,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          if (action case final action?) ...[
            Gaps.h16,
            CustomButton(
              text: action,
              size: ButtonSize.medium,
              expand: false,
              onPressed: () => onAction?.call(),
            ),
          ],
          ...more,
        ],
      ),
    ),
  );
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.title,
    required this.done,
    required this.now,
    required this.children,
    this.last = false,
  });

  final int number;
  final String title;
  final bool done, now, last;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lit = done || now;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor:
                    now
                        ? colors.buttonBackground
                        : colors.primary.withValues(alpha: done ? .16 : .08),
                child:
                    done
                        ? Icon(Icons.check, size: 16, color: colors.primary)
                        : Text(
                          '$number',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: now ? Colors.white : colors.textSecondary,
                          ),
                        ),
              ),
              if (!last)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: colors.primary.withValues(alpha: .18),
                  ),
                ),
            ],
          ),
          Gaps.w14,
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 2, bottom: last ? 0 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    semanticsLabel:
                        '$number단계, $title${done
                            ? ', 끝났어요'
                            : now
                            ? ', 지금 할 일'
                            : ''}',
                    style: AppTextStyles.titleMedium.copyWith(
                      fontSize: 17,
                      color: lit ? colors.textPrimary : colors.textSecondary,
                    ),
                  ),
                  Gaps.h6,
                  ...children,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart'
    show ExpenseDraft;
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/reference_rate.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_save_feedback.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart'
    show scheduleClockProvider;
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart'
    show dateKey, getTripDays, initialTripDateKey, weekdayKo;

const _places = ['편의점', '식사', '카페', '교통', '쇼핑', '입장료'];

Future<void> showQuickExpenseSheet(
  BuildContext context, {
  required String tripId,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: context.colors.surface,
  builder: (_) => _QuickExpense(tripId: tripId),
);

/// 계산대 앞에서 쓰는 지출 창. 금액과 쓴 곳만 묻고 나머지는 정해 둔 값을 얼굴로
/// 보여 준다. 그 밖의 것은 지출 기록 화면에서 정한다.
class _QuickExpense extends ConsumerStatefulWidget {
  const _QuickExpense({required this.tripId});
  final String tripId;

  @override
  ConsumerState<_QuickExpense> createState() => _QuickExpenseState();
}

class _QuickExpenseState extends ConsumerState<_QuickExpense> {
  final _amount = TextEditingController();
  final _title = TextEditingController();
  late final _key = ExpenseFormKey(tripId: widget.tripId, surface: 'quick');
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    final held = ref.read(expenseFormViewModelProvider(_key));
    if (held.unknownResult) {
      _amount.text = held.sent?.amount ?? '';
      _title.text = held.sent?.title ?? '';
      _typing = !_places.contains(_title.text);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ensureExpenseData(ref, widget.tripId);
      ref
          .read(tripDashboardViewModelProvider(widget.tripId).notifier)
          .ensureRates();
      ref.listenManual(
        expenseAccessProvider(widget.tripId),
        (_, access) => _start(access),
        fireImmediately: true,
      );
      ref.listenManual(
        expenseCurrencyDefaultsProvider(widget.tripId),
        (_, _) => _suggest(),
        fireImmediately: true,
      );
    });
  }

  /// 여행과 목적지 통화는 어느 쪽이 먼저 올지 모르므로 둘 다 온 뒤에 권한다.
  void _suggest() {
    final destination =
        _codes(
          ref.read(expenseCurrencyDefaultsProvider(widget.tripId)),
        ).firstOrNull;
    if (destination == null) return;
    ref
        .read(expenseFormViewModelProvider(_key).notifier)
        .applySuggestedCurrency(destination);
  }

  void _start(ExpenseAccess? access) {
    if (access == null) return;
    final trip = access.workspace.trip;
    final days = getTripDays(trip.startDate, trip.endDate);
    ref
        .read(expenseFormViewModelProvider(_key).notifier)
        .initializeForCreate(
          currency: trip.baseCurrency,
          expenseDate: initialTripDateKey(
            days.isEmpty ? [DateTime.now()] : days,
            ref.read(scheduleClockProvider)(),
          ),
          paidBy: access.viewer.userId,
          splitMemberIds: access.members.keys.toList(),
        );
    _suggest();
  }

  void _startOver(ExpenseAccess access) {
    setState(() {
      _amount.clear();
      _title.clear();
      _typing = false;
    });
    ref.read(expenseFormViewModelProvider(_key).notifier).startOver();
    _start(access);
  }

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final saving = ref.watch(
      expenseFormViewModelProvider(_key).select((s) => s.isSaving && !s.stored),
    );
    void hold(Object _) {}
    // 저장하는 동안 닫히면 거절된 것을 알릴 곳이 없다. 바깥을 누르거나 아래로
    // 끌어도 저장의 답이 올 때까지만 남는다. 목록을 다시 읽는 것은 기다리지 않는다.
    return PopScope(
      canPop: !saving,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: saving ? hold : null,
        onVerticalDragUpdate: saving ? hold : null,
        onVerticalDragEnd: saving ? hold : null,
        child: AbsorbPointer(
          absorbing: saving,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 22),
                decoration: BoxDecoration(
                  color: context.colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Flexible(child: _window(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _window(BuildContext context) {
    final colors = context.colors;
    final access = ref.watch(expenseAccessProvider(widget.tripId));
    final state = ref.watch(expenseFormViewModelProvider(_key));
    final form = ref.read(expenseFormViewModelProvider(_key).notifier);
    final day = ref.watch(
      tripDashboardViewModelProvider(widget.tripId).select(
        (s) => (
          base: s.userBaseCurrency,
          rates: s.rates,
          quotedAt: s.ratesQuotedAt,
          fetchedAt: s.ratesFetchedAt,
          loading: s.ratesLoading,
        ),
      ),
    );
    if (state.stored && !state.saved) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                '경비를 저장했어요.',
                style: AppTextStyles.titleLarge.copyWith(
                  fontSize: 20,
                  color: colors.textPrimary,
                ),
              ),
            ),
            Gaps.h8,
            Text(
              '목록을 새로 읽고 있어요. 닫아도 괜찮아요.',
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
            Gaps.h20,
            CustomButton.outlined(
              text: '닫기',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    }
    if (state.saved || access == null) {
      return SizedBox(
        height: 320,
        child: ExpenseReadRecovery(
          widget.tripId,
          saved: state.saved,
          close: state.saved,
        ),
      );
    }
    if (!state.isInitialized) {
      return const SizedBox(
        height: 320,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final base = access.workspace.trip.baseCurrency;
    final catalog = access.read.catalog;
    final foreign = state.currency != base;
    final sent = state.unknownResult ? state.sent : null;
    final fx =
        sent?.currency == state.currency
            ? sent!.fx
            : referenceRate(
              currency: state.currency,
              base: base,
              ratesBase: day.base,
              rates: day.rates,
              quotedAt: day.quotedAt,
              fetchedAt: day.fetchedAt,
            );
    final minor = convertedMinor(
      amount: _amount.text,
      fx: fx,
      currency: state.currency,
      base: base,
      catalog: catalog.values,
    );
    final exponent = catalog[base]!.exponent;
    final sharers = state.splitMemberIds.length;
    final each =
        minor == null || sharers == 0
            ? null
            : baseMoney(minor ~/ BigInt.from(sharers), base, exponent);
    final labels = SettlementMemberLabels.of(access.workspace);
    final members = access.members.values.toList();
    final heading = AppTextStyles.bodySmall.copyWith(
      fontWeight: FontWeight.bold,
      color: colors.textPrimary,
    );

    final currencies = [
      for (final code in {
        ..._codes(ref.watch(expenseCurrencyDefaultsProvider(widget.tripId))),
        state.currency,
        base,
      })
        AppChip(
          label: unitWord(code).trim(),
          selected: code == state.currency,
          onTap: () => form.selectCurrency(code, baseCurrency: base),
        ),
    ];
    // 통화가 많거나 글자가 크면 금액 아래로 내려, 적은 금액이 가려지지 않게 한다.
    final inline =
        currencies.length <= 2 &&
        MediaQuery.sizeOf(context).width >= 360 &&
        MediaQuery.textScalerOf(context).scale(10) < 12;
    final amountStyle = AppTextStyles.titleLarge.copyWith(
      fontSize: 40,
      color: colors.textPrimary,
    );
    final amount = Semantics(
      label: '금액',
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: TextField(
          key: const Key('quick-amount'),
          controller: _amount,
          autofocus: true,
          onChanged: (_) {
            form.keepCurrency();
            setState(() {});
          },
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: '얼마?',
            hintStyle: amountStyle.copyWith(
              color: colors.textSecondary.withValues(alpha: .6),
            ),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          style: amountStyle,
        ),
      ),
    );

    final trip = access.workspace.trip;
    final date = state.expenseDate!;
    final written = DateTime.parse(date);
    final elsewhere = date != dateKey(ref.read(scheduleClockProvider)());
    final notice =
        state.reselectPayer
            ? '낸 사람이 여행을 떠났어요. 다시 골라 주세요.'
            : state.reselectBeneficiaries
            ? '나눌 사람이 여행을 떠났어요.'
            : sent == null
            ? state.saveNotice
            : _unchanged(state, sent)
            ? '앞서 적은 것이 저장됐는지 확인하지 못했어요. 그대로 다시 누르면 두 번 적히지 않아요.'
            : '앞서 적은 것이 저장됐는지 확인하지 못했어요. 바꿔서 적으면 새 경비가 되니 목록을 먼저 확인해 주세요.';

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (inline)
                      Row(
                        children: [
                          Expanded(child: amount),
                          for (final chip in currencies)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: AppSpacing.s6,
                              ),
                              child: chip,
                            ),
                        ],
                      )
                    else ...[
                      amount,
                      Gaps.h8,
                      Wrap(
                        spacing: AppSpacing.s8,
                        runSpacing: AppSpacing.s8,
                        children: currencies,
                      ),
                      Gaps.h8,
                    ],
                    Text(
                      !foreign
                          ? ' '
                          : fx == null
                          ? '${day.loading ? '환율을 받는 중이에요.' : '환율을 받지 못했어요.'} '
                              '지금 적으면 환율을 정할 때까지 합계에서 빠져요.'
                          : [
                            if (minor != null)
                              '약 ${baseMoney(minor, base, exponent)}',
                            rateLine(fx, state.currency, base),
                          ].join(' · '),
                      style: AppTextStyles.bodySmall.copyWith(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                    if (elsewhere)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            foregroundColor: context.primaryTint.text,
                          ),
                          onPressed:
                              () => _pickDate(
                                written,
                                getTripDays(trip.startDate, trip.endDate),
                              ),
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 16,
                          ),
                          label: Text(
                            '${written.month}월 ${written.day}일 ${weekdayKo(written)}요일로 적어요 · 바꾸기',
                          ),
                        ),
                      )
                    else
                      Gaps.h16,
                    Wrap(
                      spacing: AppSpacing.s8,
                      runSpacing: AppSpacing.s8,
                      children: [
                        for (final place in _places)
                          AppChip(
                            label: place,
                            selected: !_typing && _title.text == place,
                            onTap:
                                () => setState(() {
                                  _typing = false;
                                  _title.text = place;
                                }),
                          ),
                        AppChip(
                          label: '직접 적기',
                          icon: Icons.edit_outlined,
                          selected: _typing,
                          onTap:
                              () => setState(() {
                                _typing = true;
                                _title.clear();
                              }),
                        ),
                      ],
                    ),
                    if (_typing) ...[
                      Gaps.h8,
                      TextField(
                        controller: _title,
                        autofocus: true,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: '어디에 썼나요?',
                        ),
                      ),
                    ],
                    Gaps.h20,
                    Text('낸 사람', style: heading),
                    Gaps.h8,
                    _Faces(
                      role: '낸 사람',
                      members: members,
                      labels: labels,
                      chosen: {if (state.paidBy case final id?) id},
                      onTap: (id) => form.selectPayer(id),
                    ),
                    Gaps.h16,
                    Row(
                      children: [
                        Text('나눌 사람', style: heading),
                        const Spacer(),
                        if (each != null)
                          Text(
                            '한 사람 약 $each',
                            style: AppTextStyles.bodySmall.copyWith(
                              fontSize: 13,
                              color: colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    Gaps.h8,
                    _Faces(
                      role: '나눌 사람',
                      members: members,
                      labels: labels,
                      chosen: state.splitMemberIds.toSet(),
                      onTap:
                          (id) => form.toggleSplitMember(
                            id,
                            !state.splitMemberIds.contains(id),
                          ),
                    ),
                  ],
                ),
              ),
            ),
            // 자판이 올라와도 저장은 늘 그 위에 보인다.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (notice != null) ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        notice,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.danger,
                        ),
                      ),
                    ),
                    Gaps.h8,
                    if (state.reselectBeneficiaries && sharers > 0) ...[
                      CustomButton.outlined(
                        text: '남은 $sharers명이 나누기',
                        size: ButtonSize.medium,
                        onPressed: form.keepRemainingSharers,
                      ),
                      Gaps.h8,
                    ],
                    if (sent != null) ...[
                      CustomButton.outlined(
                        text: '이건 두고 새 경비 적기',
                        size: ButtonSize.medium,
                        enabled: !state.isSaving,
                        onPressed: () => _startOver(access),
                      ),
                      Gaps.h8,
                    ],
                  ],
                  CustomButton(
                    text: '기록하기',
                    isLoading: state.isSaving,
                    enabled: state.memberNotice == null,
                    onPressed: () {
                      submitExpenseForm(
                        ref,
                        _key,
                        access,
                        title: _title.text,
                        amount: _amount.text,
                        rate: '',
                        reference: fx,
                        note: '',
                      );
                    },
                  ),
                  TextButton(
                    // 결과를 모르는 채 넘어가 다시 적으면 두 번 적힌다.
                    onPressed:
                        state.unknownResult
                            ? null
                            : () {
                              final router = GoRouter.of(context);
                              final ExpenseDraft draft = (
                                title: _title.text,
                                amount: _amount.text,
                                currency: state.currency,
                                expenseDate: date,
                                paidBy: state.paidBy,
                                splitMemberIds: state.splitMemberIds,
                                fx: fx,
                              );
                              Navigator.of(context).pop();
                              router.push(
                                '/trips/${widget.tripId}/expense/add',
                                extra: draft,
                              );
                            },
                    child: const Text('날짜, 메모, 개인 지출까지 적기'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 보낸 것과 지금 적힌 것이 같아야 같은 경비로 다시 보낸다.
  bool _unchanged(ExpenseFormState state, SentExpense sent) {
    final params = state.intent!.params;
    final sharers = (params['p_participant_ids'] as List).toSet();
    return _title.text.trim() == sent.title &&
        _amount.text.trim() == sent.amount &&
        state.currency == sent.currency &&
        state.expenseDate == params['p_expense_date'] &&
        state.paidBy == params['p_paid_by'] &&
        state.splitMemberIds.length == sharers.length &&
        sharers.containsAll(state.splitMemberIds);
  }

  Future<void> _pickDate(DateTime written, List<DateTime> days) async {
    if (days.isEmpty) return;
    final picked = await showDatePicker(
      context: context,
      helpText: '쓴 날짜 선택',
      initialDate: written,
      firstDate: days.first,
      lastDate: days.last,
      locale: const Locale('ko', 'KR'),
    );
    if (!mounted || picked == null) return;
    ref
        .read(expenseFormViewModelProvider(_key).notifier)
        .selectExpenseDate(dateKey(picked));
  }

  static List<String> _codes(
    AsyncValue<Result<ExpenseCurrencyDefaults, Exception>> defaults,
  ) =>
      defaults.asData?.value.when(
        success: (d) => d.orderedCurrencies,
        failure: (_) => null,
      ) ??
      const [];
}

class _Faces extends StatelessWidget {
  const _Faces({
    required this.role,
    required this.members,
    required this.labels,
    required this.chosen,
    required this.onTap,
  });

  final String role;
  final List<TripMember> members;
  final SettlementMemberLabels labels;
  final Set<String> chosen;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final member in members)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.s8),
              child: Semantics(
                button: true,
                selected: chosen.contains(member.id),
                label: '$role ${labels.label(member.id)}',
                excludeSemantics: true,
                onTap: () => onTap(member.id),
                child: InkWell(
                  onTap: () => onTap(member.id),
                  borderRadius: BorderRadius.circular(28),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
                    decoration: BoxDecoration(
                      color:
                          chosen.contains(member.id)
                              ? colors.primary.withValues(alpha: .1)
                              : null,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color:
                            chosen.contains(member.id)
                                ? colors.primary
                                : colors.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        AppAvatar(
                          avatarUrl: member.avatarUrl,
                          name: labels.label(member.id),
                          radius: 18,
                        ),
                        Gaps.w8,
                        Text(
                          labels.label(member.id),
                          style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.w600,
                            color:
                                chosen.contains(member.id)
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

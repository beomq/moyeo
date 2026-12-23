import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_save_feedback.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_memo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';

import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_type_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_not_found_state.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_payer_dropdown.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';

class AddExpenseScreen extends ConsumerStatefulWidget {
  final String tripId;
  final String? scheduleId;
  final String? expenseId;

  const AddExpenseScreen({
    super.key,
    required this.tripId,
    this.scheduleId,
    this.expenseId,
  });

  bool get isEditMode => expenseId != null;

  @override
  ConsumerState<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends ConsumerState<AddExpenseScreen> {
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final _fxRateController = TextEditingController(text: '1');

  late final ExpenseFormKey _formKey;
  final _noteController = TextEditingController();
  late final bool _connected;
  late final WorkspaceViewerIdentity? _viewer;

  @override
  void initState() {
    super.initState();
    _connected = ref.read(expenseBackendProvider);
    _viewer = ref.read(currentWorkspaceViewerProvider);
    _formKey = ExpenseFormKey(
      tripId: widget.tripId,
      surface: 'standard',
      expenseId: widget.expenseId,
      scheduleId: widget.scheduleId,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _viewer != ref.read(currentWorkspaceViewerProvider)) {
        return;
      }
      if (_connected) ensureExpenseData(ref, widget.tripId);
      if (_connected) {
        ref.listenManual(expenseAccessProvider(widget.tripId), (_, access) {
          if (access != null) _initializeForm(access.workspace);
        }, fireImmediately: true);
      } else {
        ref.listenManual(
          currentUserTripWorkspaceProvider(widget.tripId),
          (_, next) => next.whenOrNull(success: _initializeForm),
          fireImmediately: true,
        );
      }
      ref.listenManual(
        expenseCurrencyDefaultsProvider(widget.tripId),
        (_, next) => next.whenData(
          (result) =>
              result.when(success: _applyCurrencyDefaults, failure: (_) {}),
        ),
        fireImmediately: true,
      );
    });
  }

  @override
  void dispose() {
    _noteController.dispose();
    _titleController.dispose();
    _amountController.dispose();
    _fxRateController.dispose();
    super.dispose();
  }

  void _initializeForm(TripWorkspace workspace) {
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);
    final formState = ref.read(expenseFormViewModelProvider(_formKey));
    if (formState.isInitialized) return;
    if (widget.isEditMode ||
        _viewer != ref.read(currentWorkspaceViewerProvider)) {
      return;
    }
    final tripDays = _getTripDays(
      workspace.trip.startDate,
      workspace.trip.endDate,
    );
    final memberIds =
        workspace.members
            .where((m) => m.status == 'accepted')
            .map((member) => member.id)
            .toList();
    form.initializeForCreate(
      currency: workspace.trip.baseCurrency,
      expenseDate: _dateKey(tripDays.first),
      paidBy:
          _viewer?.userId ??
          (workspace.members.isEmpty ? null : workspace.members.first.id),
      splitMemberIds: memberIds,
    );
    ref
        .read(expenseCurrencyDefaultsProvider(widget.tripId))
        .whenData(
          (result) =>
              result.when(success: _applyCurrencyDefaults, failure: (_) {}),
        );
  }

  void _applyCurrencyDefaults(ExpenseCurrencyDefaults defaults) {
    if (widget.isEditMode ||
        _viewer != ref.read(currentWorkspaceViewerProvider)) {
      return;
    }
    final workspace = ref
        .read(currentUserTripWorkspaceProvider(widget.tripId))
        .maybeWhen(success: (value) => value, orElse: () => null);
    if (workspace == null) return;
    final stopId =
        workspace.schedules
            .where((schedule) => schedule.id == widget.scheduleId)
            .firstOrNull
            ?.stopId;
    final currency = defaults.resolve(
      stopId: stopId,
      fallbackCurrency: workspace.trip.baseCurrency,
    );
    final changed = ref
        .read(expenseFormViewModelProvider(_formKey).notifier)
        .applySuggestedCurrency(currency);
    if (changed) {
      _fxRateController.text =
          currency == workspace.trip.baseCurrency ? '1' : '';
    }
  }

  String _weekdayKo(DateTime date) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    return weekdays[date.weekday - 1];
  }

  List<DateTime> _getTripDays(String startDate, String endDate) {
    try {
      final start = DateTime.parse(startDate);
      final end = DateTime.parse(endDate);
      final days = <DateTime>[];
      for (
        var cursor = start;
        !cursor.isAfter(end);
        cursor = cursor.add(const Duration(days: 1))
      ) {
        days.add(cursor);
        if (days.length >= 366) break;
      }
      return days.isEmpty ? [start] : days;
    } catch (_) {
      return [DateTime.now()];
    }
  }

  String _dateKey(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  InputDecoration _inputDeco(String hintText, {Widget? prefix}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      filled: true,
      fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
      hintText: hintText,
      hintStyle: AppTextStyles.bodyMedium.copyWith(
        color: AppColors.of(context).textSecondary,
        fontSize: 14,
      ),
      border: OutlineInputBorder(
        borderRadius: AppDecorations.borderLarge,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: AppDecorations.borderLarge,
        borderSide: BorderSide(
          color: AppColors.of(context).primary,
          width: AppBorders.widthRegular,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s16,
      ),
      prefix: prefix,
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      currentUserTripWorkspaceProvider(widget.tripId),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_viewer != ref.watch(currentWorkspaceViewerProvider)) {
      return const Scaffold(body: ExpenseNotFoundState());
    }
    final currentUserId = _viewer?.userId;
    final metrics = AdaptiveLayout.of(context);
    final access =
        _connected ? ref.watch(expenseAccessProvider(widget.tripId)) : null;
    final row = access?.read.byExpenseId[widget.expenseId];
    final ledger = row?.ledger;
    final legacy =
        row != null &&
        row.expense.visibility == ExpenseVisibility.trip &&
        (ledger == null || ledger.fx.kind == FxKind.legacyUnknown);
    final decimalRead =
        row != null && (ledger == null || legacy)
            ? ref.watch(expenseDecimalsProvider(row))
            : null;
    final decimals = decimalRead?.asData?.value;
    final catalog = access?.read.catalog.values ?? _fallbackCurrencyCatalog;
    final formState = ref.watch(expenseFormViewModelProvider(_formKey));
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      appBar: AppBar(
        backgroundColor: AppColors.of(context).background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back,
            color: AppColors.of(context).textPrimary,
          ),
          onPressed: () => context.pop(),
        ),
        title: Text(
          widget.isEditMode ? '지출 수정' : '지출 기록',
          style: AppTextStyles.titleMedium.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.of(context).textPrimary,
          ),
        ),
      ),
      body: workspaceState.when(
        initial:
            () => Center(
              child: CircularProgressIndicator(
                color: AppColors.of(context).primary,
              ),
            ),
        loading:
            () => Center(
              child: CircularProgressIndicator(
                color: AppColors.of(context).primary,
              ),
            ),
        error:
            (msg) => AppErrorState(
              message: msg,
              onRetry:
                  () =>
                      ref
                          .read(
                            currentUserTripWorkspaceProvider(
                              widget.tripId,
                            ).notifier,
                          )
                          .retryFailedReads(),
            ),
        success: (workspace) {
          final tripDays = _getTripDays(
            workspace.trip.startDate,
            workspace.trip.endDate,
          );
          if (formState.saved) {
            return ExpenseReadRecovery(widget.tripId, saved: true, close: true);
          }
          if (_connected && access == null || decimalRead?.hasError == true) {
            return ExpenseFormBody(
              recovery: ExpenseReadRecovery(widget.tripId),
            );
          }
          if (widget.isEditMode) {
            if (row == null || row.expense.createdBy != currentUserId) {
              return const ExpenseNotFoundState();
            }
            if (decimalRead != null && decimals == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final expense = row.expense;
            final exponent = access!.read.catalog[expense.currency]?.exponent;
            if (exponent == null ||
                expense.expenseDate.length < 10 ||
                ledger != null && ledger.originalCurrency != expense.currency) {
              return ExpenseReadRecovery(widget.tripId);
            }
            if (formState.isInitialized &&
                !identical(expense, formState.editingExpense)) {
              return const Center(child: Text('내역이 변경되었습니다. 닫고 다시 열어 주세요.'));
            }
            if (!formState.isInitialized) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted ||
                    !access.read.current ||
                    _viewer != ref.read(currentWorkspaceViewerProvider)) {
                  return;
                }
                _titleController.text = expense.title;
                _noteController.text = expenseNote(expense);
                _amountController.text =
                    decimals?.amount ??
                    MoneyMinor.format(
                      ledger!.originalAmountMinor,
                      exponent: exponent,
                    );
                _fxRateController.text = FxQuote.toQuote(
                  decimals?.rate ?? ledger!.fx.rate,
                  expense.currency,
                  workspace.trip.baseCurrency,
                );
                form.initializeForEdit(expense);
              });
            }
          }
          if (!formState.isInitialized) {
            return Center(
              child: CircularProgressIndicator(
                color: AppColors.of(context).primary,
              ),
            );
          }

          final base = workspace.trip.baseCurrency;
          final unit = FxQuote.unit(formState.currency, base);
          final writable =
              access != null &&
              (row == null ? access.editor : access.canEdit(row));
          final members = access?.members.values ?? workspace.members;
          final labels = SettlementMemberLabels.of(
            access?.workspace ?? workspace,
          );
          final missingPayer =
              formState.reselectPayer &&
              formState.visibility == ExpenseVisibility.trip;
          final currentMember = members.firstWhere(
            (m) =>
                m.id ==
                (formState.visibility == ExpenseVisibility.private
                    ? currentUserId
                    : formState.paidBy),
            orElse:
                () =>
                    workspace.members.isNotEmpty
                        ? workspace.members.first
                        : const TripMember(
                          id: '',
                          name: '나',
                          role: 'viewer',
                          status: 'accepted',
                        ),
          );

          final content = SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: metrics.contentMaxWidth),
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: metrics.horizontalPadding,
                    vertical: AppSpacing.s10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!writable)
                        const Text('읽기 전용 · 수정 권한 또는 정산 상태를 확인해 주세요.'),
                      // 안내 배너
                      Container(
                        padding: AppSpacing.all16,
                        decoration: BoxDecoration(
                          color: AppColors.of(
                            context,
                          ).primary.withValues(alpha: 0.06),
                          borderRadius: AppDecorations.borderLarge,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: AppColors.of(context).primary,
                                ),
                                Gaps.w8,
                                Text(
                                  '정산 용도와 공개 범위를 따로 선택하세요',
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.of(context).primary,
                                  ),
                                ),
                              ],
                            ),
                            Gaps.h6,
                            Text(
                              '정산 대상 여부와 여행 멤버 공개 여부는 서로 다른 설정입니다.',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.of(context).textSecondary,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Gaps.h20,

                      // 결제자와 수혜자는 별도로 선택한다.
                      Container(
                        padding: AppSpacing.all16,
                        decoration: BoxDecoration(
                          color: AppColors.of(context).surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade100,
                          ),
                        ),
                        child: Row(
                          children: [
                            if (missingPayer)
                              const Icon(Icons.person_outline, size: 40)
                            else
                              AppAvatar(
                                avatarUrl: currentMember.avatarUrl,
                                name: labels.label(
                                  currentMember.id,
                                  fallback: '나',
                                ),
                                radius: 20,
                                backgroundColor: AppColors.of(
                                  context,
                                ).primary.withAlpha(20),
                                textStyle: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            Gaps.w12,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '결제자',
                                    style: AppTextStyles.caption.copyWith(
                                      color:
                                          AppColors.of(context).textSecondary,
                                    ),
                                  ),
                                  Gaps.h2,
                                  Text(
                                    missingPayer
                                        ? '미선택'
                                        : labels.label(currentMember.id),
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.of(context).textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!widget.isEditMode &&
                                formState.visibility ==
                                    ExpenseVisibility.trip) ...[
                              Gaps.w12,
                              Flexible(
                                child: ExpensePayerDropdown(
                                  access: access,
                                  members: members,
                                  labels: labels,
                                  value: formState.paidBy,
                                  onChanged: form.selectPayer,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Gaps.h24,

                      // 정산 용도 선택
                      Text(
                        '정산 용도',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.of(context).textPrimary,
                        ),
                      ),
                      Gaps.h12,
                      ExpenseTypeSelector(
                        selectedType: formState.usage.paymentType,
                        onTypeChanged:
                            (value) => form.selectUsage(
                              ExpenseUsageX.fromPaymentType(value),
                            ),
                      ),
                      Gaps.h16,

                      if (formState.visibility == ExpenseVisibility.trip) ...[
                        Text(
                          '정산 수혜자',
                          style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.of(context).textPrimary,
                          ),
                        ),
                        Gaps.h8,
                        Wrap(
                          spacing: AppSpacing.s8,
                          runSpacing: AppSpacing.s4,
                          children:
                              members.map((member) {
                                final selected = formState.splitMemberIds
                                    .contains(member.id);
                                return FilterChip(
                                  key: ValueKey(
                                    'expense-beneficiary-${member.id}',
                                  ),
                                  selected: selected,
                                  label: ExpenseMemberLabel(
                                    labels.label(member.id),
                                  ),
                                  onSelected:
                                      access?.editor == false
                                          ? null
                                          : (value) => form.toggleSplitMember(
                                            member.id,
                                            value,
                                          ),
                                );
                              }).toList(),
                        ),
                        Gaps.h16,
                      ],

                      Text(
                        '공개 범위',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.of(context).textPrimary,
                        ),
                      ),
                      Gaps.h10,
                      ExpenseVisibilitySelector(
                        visibility: formState.visibility,
                        onChanged: (visibility) {
                          if (visibility == ExpenseVisibility.private) {
                            form.replaceSplitMemberIds(const []);
                          }
                          form.selectVisibility(visibility);
                        },
                      ),
                      Gaps.h16,

                      // 선택된 유형 설명
                      Container(
                        padding: AppSpacing.all14,
                        decoration: BoxDecoration(
                          color:
                              isDark
                                  ? const Color(0xFF1E1E24)
                                  : const Color(0xFFF9FAFB),
                          borderRadius: AppDecorations.borderLarge,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.lightbulb_outline,
                              size: 18,
                              color: AppColors.of(context).textSecondary,
                            ),
                            Gaps.w8,
                            Expanded(
                              child: Text(
                                formState.usage.description,
                                style: AppTextStyles.caption.copyWith(
                                  color: AppColors.of(context).textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Gaps.h24,

                      // 지출 내용
                      Text(
                        '지출 내용',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.of(context).textPrimary,
                        ),
                      ),
                      Gaps.h10,
                      TextField(
                        controller: _titleController,
                        decoration: _inputDeco('예: 홍대지 저녁 식사, 택시비'),
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Gaps.h20,

                      Text(
                        '메모',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Gaps.h10,
                      TextField(
                        controller: _noteController,
                        decoration: _inputDeco('선택 입력'),
                      ),
                      Gaps.h16,
                      // 금액 및 통화
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final stackFields = constraints.maxWidth < 330;
                          final amountField = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '지출 금액',
                                style: AppTextStyles.bodySmall.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.of(context).textPrimary,
                                ),
                              ),
                              Gaps.h10,
                              TextField(
                                controller: _amountController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: _inputDeco('금액을 입력하세요'),
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          );
                          final currencyField = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '통화',
                                style: AppTextStyles.bodySmall.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.of(context).textPrimary,
                                ),
                              ),
                              Gaps.h10,
                              CustomDropdownFormField<String>(
                                value: formState.currency,
                                decoration: _inputDeco(''),
                                buttonPadding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s8,
                                ),
                                iconSize: 14,
                                items:
                                    catalog
                                        .where((entry) => entry.active)
                                        .map((entry) => entry.code)
                                        .map(
                                          (c) => DropdownMenuItem(
                                            value: c,
                                            child: Text(
                                              c == 'KRW'
                                                  ? 'KRW (₩)'
                                                  : c == 'JPY'
                                                  ? 'JPY (¥)'
                                                  : c,
                                              style: AppTextStyles.caption
                                                  .copyWith(fontSize: 13),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    form.selectCurrency(
                                      val,
                                      baseCurrency: workspace.trip.baseCurrency,
                                    );
                                    if (val != formState.currency) {
                                      _fxRateController.text =
                                          val == base ? '1' : '';
                                    }
                                  }
                                },
                              ),
                            ],
                          );

                          if (stackFields) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [amountField, Gaps.h16, currencyField],
                            );
                          }

                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 3, child: amountField),
                              Gaps.w12,
                              Expanded(flex: 2, child: currencyField),
                            ],
                          );
                        },
                      ),
                      Gaps.h16,

                      // 환율
                      if (formState.currency !=
                          workspace.trip.baseCurrency) ...[
                        Text(
                          '직접 환산율 · $unit ${formState.currency}당 $base',
                          style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.of(context).textPrimary,
                          ),
                        ),
                        Gaps.h10,
                        TextField(
                          controller: _fxRateController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: _inputDeco(
                            '$unit ${formState.currency} = ? $base',
                          ),
                          style: AppTextStyles.bodyMedium,
                        ),
                        Gaps.h8,
                        Text(
                          formState.visibility == ExpenseVisibility.private ||
                                  widget.isEditMode
                              ? '기준 통화로 환산할 양수 환율이 필요합니다.'
                              : '환율을 모르면 비워 두세요. 합계에서 제외되는 초안으로 저장한 뒤 확정할 수 있습니다.',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.of(context).warning,
                          ),
                        ),
                        Gaps.h16,
                      ],

                      // 결제일
                      Text(
                        '결제 일자',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.of(context).textPrimary,
                        ),
                      ),
                      Gaps.h10,
                      CustomDropdownFormField<String>(
                        value: formState.expenseDate,
                        decoration: _inputDeco(''),
                        items:
                            tripDays.map((d) {
                              final label =
                                  '${d.month}/${d.day} (${_weekdayKo(d)})';
                              return DropdownMenuItem(
                                value: _dateKey(d),
                                child: Text(
                                  label,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 13,
                                  ),
                                ),
                              );
                            }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            form.selectExpenseDate(val);
                          }
                        },
                      ),
                      Gaps.h24,

                      // 하단 안내
                      Container(
                        padding: AppSpacing.all14,
                        decoration: BoxDecoration(
                          color:
                              isDark
                                  ? const Color(0xFF1E1E24)
                                  : const Color(0xFFF9FAFB),
                          borderRadius: AppDecorations.borderLarge,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              formState.visibility == ExpenseVisibility.private
                                  ? Icons.lock_outline
                                  : Icons.group_outlined,
                              size: 16,
                              color:
                                  formState.visibility ==
                                          ExpenseVisibility.private
                                      ? AppColors.of(context).warning
                                      : AppColors.of(context).textSecondary,
                            ),
                            Gaps.w8,
                            Expanded(
                              child: Text(
                                formState.visibility ==
                                        ExpenseVisibility.private
                                    ? '이 경비는 작성자만 볼 수 있습니다.'
                                    : '이 경비는 여행 멤버와 공유됩니다.',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11,
                                  color: AppColors.of(context).textSecondary,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Gaps.h24,

                      if (legacy &&
                          access != null &&
                          access.canReviewLedger(row)) ...[
                        const Text('이전 기록의 원금과 환율, 기존 분담을 확인한 뒤 원장을 확정하세요.'),
                        OutlinedButton(
                          onPressed:
                              formState.isSaving
                                  ? null
                                  : () => submitExpenseForm(
                                    ref,
                                    _formKey,
                                    access,
                                    title: _titleController.text,
                                    amount: _amountController.text,
                                    rate: _fxRateController.text,
                                    note: _noteController.text,
                                    decimals: decimals,
                                    review: true,
                                  ),
                          child: const Text('기존 분담으로 원장 확정'),
                        ),
                      ],
                      if (formState.memberNotice case final notice?) ...[
                        Text(
                          notice,
                          style: TextStyle(color: context.colors.danger),
                        ),
                        Gaps.h12,
                      ],
                      if (formState.saveNotice case final message?) ...[
                        Text(
                          message,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: context.colors.danger,
                          ),
                        ),
                        Gaps.h12,
                      ],
                      if (writable)
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 56),
                            backgroundColor: AppColors.of(context).primary,
                            shape: RoundedRectangleBorder(
                              borderRadius: AppDecorations.borderLarge,
                            ),
                          ),
                          onPressed:
                              formState.isSaving ||
                                      formState.memberNotice != null
                                  ? null
                                  : () => submitExpenseForm(
                                    ref,
                                    _formKey,
                                    access,
                                    title: _titleController.text,
                                    amount: _amountController.text,
                                    rate: _fxRateController.text,
                                    note: _noteController.text,
                                    decimals: decimals,
                                  ),
                          child:
                              formState.isSaving
                                  ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                    ),
                                  )
                                  : Text(
                                    widget.isEditMode ? '수정 완료' : '등록 완료',
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                        ),
                      Gaps.h24,
                    ],
                  ),
                ),
              ),
            ),
          );
          return ExpenseFormBody(
            form: AbsorbPointer(absorbing: formState.isSaving, child: content),
          );
        },
      ),
    );
  }
}

const _fallbackCurrencyCatalog = <CurrencyCatalogEntry>[
  CurrencyCatalogEntry(code: 'CHF', exponent: 2, active: true),
  CurrencyCatalogEntry(code: 'EUR', exponent: 2, active: true),
  CurrencyCatalogEntry(code: 'GBP', exponent: 2, active: true),
  CurrencyCatalogEntry(code: 'JPY', exponent: 0, active: true),
  CurrencyCatalogEntry(code: 'KRW', exponent: 0, active: true),
  CurrencyCatalogEntry(code: 'KWD', exponent: 3, active: true),
  CurrencyCatalogEntry(code: 'USD', exponent: 2, active: true),
];

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_expense_plan.dart';

class AddExpenseBottomSheet extends ConsumerStatefulWidget {
  final ScheduleItem schedule;
  final TripWorkspace workspace;

  const AddExpenseBottomSheet({
    super.key,
    required this.schedule,
    required this.workspace,
  });

  static Future<void> show({
    required BuildContext context,
    required ScheduleItem schedule,
    required TripWorkspace workspace,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder:
          (context) =>
              AddExpenseBottomSheet(schedule: schedule, workspace: workspace),
    );
  }

  @override
  ConsumerState<AddExpenseBottomSheet> createState() =>
      _AddExpenseBottomSheetState();
}

class _AddExpenseBottomSheetState extends ConsumerState<AddExpenseBottomSheet> {
  late final TextEditingController _titleController;
  final _amountController = TextEditingController();
  final _fxRateController = TextEditingController(text: '1.0');
  final _noteController = TextEditingController();
  late final ExpenseFormKey _formKey;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.schedule.title);
    _formKey = ExpenseFormKey(
      tripId: widget.workspace.trip.id,
      scheduleId: widget.schedule.id,
      surface: 'schedule',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(expenseFormViewModelProvider(_formKey).notifier)
          .initializeForCreate(
            currency: widget.workspace.trip.baseCurrency,
            expenseDate: _scheduleExpenseDate(
              widget.schedule,
              widget.workspace.trip,
            ),
            splitMemberIds:
                widget.workspace.members.map((member) => member.id).toList(),
            paidBy:
                widget.workspace.members
                    .where((member) => member.id == widget.schedule.createdBy)
                    .firstOrNull
                    ?.id ??
                (widget.workspace.members.isEmpty
                    ? null
                    : widget.workspace.members.first.id),
          );
      ref.listenManual(
        expenseCurrencyDefaultsProvider(widget.workspace.trip.id),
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
    _titleController.dispose();
    _amountController.dispose();
    _fxRateController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _applyCurrencyDefaults(ExpenseCurrencyDefaults defaults) {
    final currency = defaults.resolve(
      stopId: widget.schedule.stopId,
      fallbackCurrency: widget.workspace.trip.baseCurrency,
    );
    final changed = ref
        .read(expenseFormViewModelProvider(_formKey).notifier)
        .applySuggestedCurrency(currency);
    if (changed) {
      _fxRateController.text =
          currency == widget.workspace.trip.baseCurrency ? '1' : '';
    }
  }

  String _scheduleExpenseDate(ScheduleItem schedule, Trip trip) {
    final localDate = schedule.localStartDate;
    if (localDate != null &&
        localDate.length == 10 &&
        DateTime.tryParse(localDate) != null) {
      return localDate;
    }
    final startAt = schedule.startAt;
    if (startAt != null) {
      try {
        return DateTime.parse(startAt).toIso8601String().substring(0, 10);
      } on FormatException {
        // Fall through to the trip's explicit date range.
      }
    }
    return trip.startDate.substring(0, 10);
  }

  Future<void> _saveExpense() async {
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);
    final state = ref.read(expenseFormViewModelProvider(_formKey));
    final catalog = currencyDataOrNull(ref.read(currencyCatalogProvider));
    if (catalog == null) {
      _showError('통화 정보를 불러온 뒤 다시 시도해 주세요.');
      return;
    }
    form.beginSaving();
    late Result<void, Exception> result;
    if (state.visibility == ExpenseVisibility.trip) {
      try {
        final plan = GlobalCurrencyExpensePlan.build(
          catalog: catalog,
          title: _titleController.text,
          amountText: _amountController.text,
          originalCurrency: state.currency,
          baseCurrency: widget.workspace.trip.baseCurrency,
          rateText: _fxRateController.text,
          paidBy: state.paidBy ?? '',
          participantIds: state.splitMemberIds,
        );
        result = await ref
            .read(expensesViewModelProvider(widget.workspace.trip.id).notifier)
            .createPublicExpenseV2(
              plan: plan,
              scheduleId: widget.schedule.id,
              expenseDate: state.expenseDate!,
              usage: state.usage,
              note: _noteController.text,
            );
      } on Exception catch (error) {
        _showError(error.toString().replaceFirst('FormatException: ', ''));
        form.endSaving();
        return;
      }
    } else {
      final submission = form.validate(
        title: _titleController.text,
        amountText: _amountController.text,
        fxRateText: _fxRateController.text,
      );
      if (submission == null) {
        _showError(
          ref.read(expenseFormViewModelProvider(_formKey)).validationMessage ??
              '입력값을 확인해 주세요.',
        );
        form.endSaving();
        return;
      }
      result = await ref
          .read(expensesViewModelProvider(widget.workspace.trip.id).notifier)
          .createScheduleExpense(
            scheduleId: widget.schedule.id,
            submission: submission,
            splitMemberIds: state.splitMemberIds,
            note: _noteController.text,
          );
    }
    if (!mounted) return;
    result.when(
      success: (_) => Navigator.pop(context),
      failure: (error) => _showError('경비 추가 실패: $error'),
    );
    if (mounted) form.endSaving();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final metrics = AdaptiveLayout.of(context);
    final formState = ref.watch(expenseFormViewModelProvider(_formKey));
    final catalog =
        sl.isRegistered<CurrencyRepository>()
            ? currencyDataOrNull(ref.watch(currencyCatalogProvider)) ??
                _fallbackCurrencyCatalog
            : _fallbackCurrencyCatalog;
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);
    final bottomInset = media.viewInsets.bottom;
    final maxSheetHeight =
        media.size.height - media.padding.top - AppSpacing.s24;

    if (!formState.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: metrics.isCompact ? double.infinity : 560,
          maxHeight: maxSheetHeight,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppDecorations.radiusXLarge),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            metrics.horizontalPadding,
            AppSpacing.s12,
            metrics.horizontalPadding,
            bottomInset + AppSpacing.s20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF3E3E4A)
                              : const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Gaps.h16,
                Text(
                  '연동 경비 추가',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                Gaps.h20,
                TextField(
                  controller: _titleController,
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    labelText: '지출 내용 *',
                    labelStyle: AppTextStyles.caption.copyWith(
                      fontSize: 13,
                      color: colors.textSecondary,
                    ),
                    filled: true,
                    fillColor:
                        isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s16,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color:
                            isDark
                                ? const Color(0xFF2E2E38)
                                : Colors.grey.shade200,
                        width: AppBorders.widthRegular,
                      ),
                      borderRadius: AppDecorations.borderLarge,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: AppColors.of(context).primary,
                        width: 1.8,
                      ),
                      borderRadius: AppDecorations.borderLarge,
                    ),
                  ),
                ),
                Gaps.h14,
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stackFields = constraints.maxWidth < 330;
                    final amountField = TextField(
                      controller: _amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        labelText: '금액 *',
                        labelStyle: AppTextStyles.caption.copyWith(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                        filled: true,
                        fillColor:
                            isDark
                                ? const Color(0xFF1E1E24)
                                : Colors.grey.shade50,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s16,
                          vertical: AppSpacing.s16,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(
                            color:
                                isDark
                                    ? const Color(0xFF2E2E38)
                                    : Colors.grey.shade200,
                            width: AppBorders.widthRegular,
                          ),
                          borderRadius: AppDecorations.borderLarge,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(
                            color: AppColors.of(context).primary,
                            width: 1.8,
                          ),
                          borderRadius: AppDecorations.borderLarge,
                        ),
                      ),
                    );
                    final currencyField = CustomDropdownFormField<String>(
                      value: formState.currency,
                      decoration: InputDecoration(
                        labelText: '통화',
                        labelStyle: AppTextStyles.caption.copyWith(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                        filled: true,
                        fillColor:
                            isDark
                                ? const Color(0xFF1E1E24)
                                : Colors.grey.shade50,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s12,
                          vertical: AppSpacing.s8,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(
                            color:
                                isDark
                                    ? const Color(0xFF2E2E38)
                                    : Colors.grey.shade200,
                            width: AppBorders.widthRegular,
                          ),
                          borderRadius: AppDecorations.borderLarge,
                        ),
                      ),
                      items:
                          catalog
                              .where((entry) => entry.active)
                              .map((entry) => entry.code)
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(
                                    c,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: AppColors.of(context).textPrimary,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          form.selectCurrency(
                            val,
                            baseCurrency: widget.workspace.trip.baseCurrency,
                          );
                          _fxRateController.text =
                              val == widget.workspace.trip.baseCurrency
                                  ? '1.0'
                                  : '';
                        }
                      },
                    );

                    if (stackFields) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [amountField, Gaps.h14, currencyField],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(flex: 3, child: amountField),
                        Gaps.w10,
                        Expanded(flex: 2, child: currencyField),
                      ],
                    );
                  },
                ),
                Gaps.h14,
                DropdownButtonFormField<String>(
                  initialValue: formState.paidBy,
                  decoration: InputDecoration(
                    labelText: '결제자',
                    border: OutlineInputBorder(
                      borderRadius: AppDecorations.borderLarge,
                    ),
                  ),
                  items:
                      widget.workspace.members
                          .map(
                            (member) => DropdownMenuItem(
                              value: member.id,
                              child: Text(member.name),
                            ),
                          )
                          .toList(),
                  onChanged: (value) {
                    if (value != null) form.selectPayer(value);
                  },
                ),
                Gaps.h14,
                TextField(
                  controller: _fxRateController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    labelText: '직접 환산율 (비우면 초안 저장)',
                    labelStyle: AppTextStyles.caption.copyWith(
                      fontSize: 13,
                      color: colors.textSecondary,
                    ),
                    filled: true,
                    fillColor:
                        isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s16,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color:
                            isDark
                                ? const Color(0xFF2E2E38)
                                : Colors.grey.shade200,
                        width: AppBorders.widthRegular,
                      ),
                      borderRadius: AppDecorations.borderLarge,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: AppColors.of(context).primary,
                        width: 1.8,
                      ),
                      borderRadius: AppDecorations.borderLarge,
                    ),
                  ),
                ),
                Gaps.h14,
                Gaps.h14,
                TextField(
                  controller: _noteController,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    labelText: '메모',
                    labelStyle: AppTextStyles.caption.copyWith(
                      fontSize: 13,
                      color: colors.textSecondary,
                    ),
                    filled: true,
                    fillColor:
                        isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s16,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color:
                            isDark
                                ? const Color(0xFF2E2E38)
                                : Colors.grey.shade200,
                        width: AppBorders.widthRegular,
                      ),
                      borderRadius: AppDecorations.borderLarge,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: AppColors.of(context).primary,
                        width: 1.8,
                      ),
                      borderRadius: AppDecorations.borderLarge,
                    ),
                  ),
                ),
                Gaps.h16,
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formState.usage == ExpenseUsage.shared
                          ? '공동 지출 (정산 대상)'
                          : '개인 지출 (정산 제외)',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    Switch.adaptive(
                      value: formState.usage == ExpenseUsage.shared,
                      activeThumbColor: colors.primary,
                      onChanged: (shared) {
                        form.selectUsage(
                          shared ? ExpenseUsage.shared : ExpenseUsage.private,
                        );
                        if (shared) {
                          form.replaceSplitMemberIds(
                            widget.workspace.members
                                .map((member) => member.id)
                                .toList(),
                          );
                        }
                      },
                    ),
                  ],
                ),
                Gaps.h12,
                Text(
                  '공개 범위',
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                Gaps.h8,
                ExpenseVisibilitySelector(
                  visibility: formState.visibility,
                  onChanged: (visibility) {
                    if (visibility == ExpenseVisibility.private) {
                      form.replaceSplitMemberIds(const []);
                    }
                    form.selectVisibility(visibility);
                  },
                ),
                Gaps.h12,
                if (formState.visibility == ExpenseVisibility.trip) ...[
                  Gaps.h8,
                  Text(
                    '정산 수혜자 선택 (결제자와 별도)',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11,
                      color: colors.textSecondary,
                    ),
                  ),
                  Gaps.h6,
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children:
                        widget.workspace.members.map((m) {
                          final isSelected = formState.splitMemberIds.contains(
                            m.id,
                          );
                          return FilterChip(
                            selected: isSelected,
                            label: Text(
                              m.name,
                              style: AppTextStyles.caption.copyWith(
                                fontWeight:
                                    isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                color:
                                    isSelected
                                        ? colors.primary
                                        : colors.textPrimary,
                              ),
                            ),
                            selectedColor: colors.primary.withValues(
                              alpha: 0.1,
                            ),
                            checkmarkColor: colors.primary,
                            onSelected: (selected) {
                              form.toggleSplitMember(m.id, selected);
                            },
                          );
                        }).toList(),
                  ),
                ],
                Gaps.h24,
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    backgroundColor: AppColors.of(context).primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppDecorations.borderMedium,
                    ),
                  ),
                  onPressed: formState.isSaving ? null : _saveExpense,
                  child: Text(
                    formState.isSaving ? '저장 중...' : '경비 등록',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Gaps.h12,
              ],
            ),
          ),
        ),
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

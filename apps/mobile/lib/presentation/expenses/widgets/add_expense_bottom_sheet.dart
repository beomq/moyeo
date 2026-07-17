import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';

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
            expenseDate: _scheduleDateKey(widget.schedule.startAt),
            splitMemberIds:
                widget.workspace.members.map((member) => member.id).toList(),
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

  String _scheduleDateKey(String startAt) {
    try {
      return DateTime.parse(startAt).toIso8601String().substring(0, 10);
    } on FormatException {
      return DateTime.now().toIso8601String().substring(0, 10);
    }
  }

  Future<void> _saveExpense() async {
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);
    final submission = form.validate(
      title: _titleController.text,
      amountText: _amountController.text,
      fxRateText: _fxRateController.text,
    );
    if (submission == null) {
      final message = ref
          .read(expenseFormViewModelProvider(_formKey))
          .validationMessage;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message ?? '입력값을 확인해주세요.')));
      return;
    }

    form.beginSaving();
    final result = await ref
        .read(expensesViewModelProvider(widget.workspace.trip.id).notifier)
        .createScheduleExpense(
          scheduleId: widget.schedule.id,
          submission: submission,
          splitMemberIds: ref
              .read(expenseFormViewModelProvider(_formKey))
              .splitMemberIds,
          note: _noteController.text,
        );
    if (!mounted) return;
    result.when(
      success: (_) => Navigator.pop(context),
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('경비 추가 실패: $error'))),
    );
    if (mounted) form.endSaving();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final metrics = AdaptiveLayout.of(context);
    final formState = ref.watch(expenseFormViewModelProvider(_formKey));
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
                          const ['KRW', 'JPY', 'USD', 'EUR']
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
                    labelText: '적용 환율 (1외화 당 원화 기준)',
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
                  onChanged: form.selectVisibility,
                ),
                Gaps.h12,
                if (formState.isSharedSettlement) ...[
                  Gaps.h8,
                  Text(
                    '함께 정산할 멤버 선택',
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

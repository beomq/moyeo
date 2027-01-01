import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_save_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/core/util/korean_schedule_time.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_payer_dropdown.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';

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
  final _fxRateController = TextEditingController(text: '1');
  final _noteController = TextEditingController();
  late final ExpenseFormKey _formKey;
  late final bool _connected;
  late final WorkspaceViewerIdentity? _viewer;

  @override
  void initState() {
    super.initState();
    _connected = ref.read(expenseBackendProvider);
    _titleController = TextEditingController(text: widget.schedule.title);
    _viewer = ref.read(expenseFormViewerProvider);
    _formKey = ExpenseFormKey(
      tripId: widget.workspace.trip.id,
      scheduleId: widget.schedule.id,
      surface: 'schedule',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _viewer != ref.read(expenseFormViewerProvider)) return;
      if (_connected) ensureExpenseData(ref, _formKey.tripId);
      ref
          .read(expenseFormViewModelProvider(_formKey).notifier)
          .initializeForCreate(
            currency: widget.workspace.trip.baseCurrency,
            expenseDate: _scheduleExpenseDate(
              widget.schedule,
              widget.workspace.trip,
            ),
            splitMemberIds:
                widget.workspace.members
                    .where((m) => m.status == 'accepted')
                    .map((member) => member.id)
                    .toList(),
            paidBy:
                _viewer?.userId ??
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
    if (_viewer != ref.read(expenseFormViewerProvider)) return;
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
    final startAt = inKoreanTime(schedule.startAt);
    if (startAt != null && DateTime.tryParse(startAt) != null) {
      return startAt.substring(0, 10);
    }
    return trip.startDate.substring(0, 10);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final metrics = AdaptiveLayout.of(context);
    final formState = ref.watch(expenseFormViewModelProvider(_formKey));
    if (_viewer != ref.watch(expenseFormViewerProvider)) {
      return const SizedBox.shrink();
    }
    final access =
        _connected ? ref.watch(expenseAccessProvider(_formKey.tripId)) : null;
    final catalog = access?.read.catalog.values ?? _fallbackCurrencyCatalog;
    if (formState.saved || _connected && access == null) {
      return ExpenseFormBody(
        recovery: Material(
          child: SafeArea(
            child: ExpenseReadRecovery(
              _formKey.tripId,
              saved: formState.saved,
              close: formState.saved,
            ),
          ),
        ),
      );
    }
    final members = access?.members.values ?? widget.workspace.members;
    final labels = SettlementMemberLabels.of(
      access?.workspace ?? widget.workspace,
    );
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);
    final bottomInset = media.viewInsets.bottom;
    final maxSheetHeight =
        media.size.height - media.padding.top - AppSpacing.s24;

    if (!formState.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final base = widget.workspace.trip.baseCurrency;
    final unit = FxQuote.unit(formState.currency, base);
    final quote = '$unit ${formState.currency}당 $base';
    final content = Align(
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
            child: WorkspaceContent(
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
                  ),
                  Gaps.h14,
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final stackFields = constraints.maxWidth < 330;
                      final amountField = TextField(
                        controller: _amountController,
                        onChanged: (_) => form.keepCurrency(),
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
                                        color:
                                            AppColors.of(context).textPrimary,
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
                            if (val != formState.currency) {
                              _fxRateController.text = val == base ? '1' : '';
                            }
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
                  ExpensePayerDropdown(
                    access: access,
                    members: members,
                    labels: labels,
                    value:
                        formState.visibility == ExpenseVisibility.private
                            ? _viewer?.userId ?? formState.paidBy
                            : formState.paidBy,
                    decoration: InputDecoration(
                      labelText: '결제자',
                      border: OutlineInputBorder(
                        borderRadius: AppDecorations.borderLarge,
                      ),
                    ),
                    onChanged:
                        formState.visibility == ExpenseVisibility.private
                            ? null
                            : form.selectPayer,
                  ),
                  Gaps.h14,
                  TextField(
                    controller: _fxRateController,
                    readOnly:
                        formState.currency ==
                        widget.workspace.trip.baseCurrency,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 13,
                      color: colors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      labelText:
                          formState.currency ==
                                  widget.workspace.trip.baseCurrency
                              ? '직접 환산율 (동일 통화 1)'
                              : formState.visibility ==
                                  ExpenseVisibility.private
                              ? '$quote 환율 (필수)'
                              : '$quote 환율 (비우면 나중에 정하기)',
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
                          members.map((m) {
                            final isSelected = formState.splitMemberIds
                                .contains(m.id);
                            return FilterChip(
                              selected: isSelected,
                              label: ExpenseMemberLabel(
                                labels.label(m.id),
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
                              onSelected:
                                  access?.editor == false
                                      ? null
                                      : (selected) => form.toggleSplitMember(
                                        m.id,
                                        selected,
                                      ),
                            );
                          }).toList(),
                    ),
                  ],
                  Gaps.h24,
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
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: AppColors.of(context).buttonBackground,
                      shape: RoundedRectangleBorder(
                        borderRadius: AppDecorations.borderMedium,
                      ),
                    ),
                    onPressed:
                        formState.isSaving ||
                                formState.memberNotice != null ||
                                access == null ||
                                !access.editor
                            ? null
                            : () => submitExpenseForm(
                              ref,
                              _formKey,
                              access,
                              title: _titleController.text,
                              amount: _amountController.text,
                              rate: _fxRateController.text,
                              note: _noteController.text,
                            ),
                    child: Text(
                      formState.isSaving
                          ? '저장 중...'
                          : access?.editor == true
                          ? '경비 등록'
                          : '읽기 전용',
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
      ),
    );
    return ExpenseFormBody(
      form: AbsorbPointer(absorbing: formState.isSaving, child: content),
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

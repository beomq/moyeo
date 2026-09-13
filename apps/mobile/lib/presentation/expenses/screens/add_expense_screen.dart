import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';

import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_type_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_not_found_state.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_expense_plan.dart';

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
  final _fxRateController = TextEditingController(text: '1.0');

  late final ExpenseFormKey _formKey;
  bool _hydratedLedgerAmount = false;

  @override
  void initState() {
    super.initState();
    _formKey = ExpenseFormKey(
      tripId: widget.tripId,
      surface: 'standard',
      expenseId: widget.expenseId,
      scheduleId: widget.scheduleId,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.listenManual(
        currentUserTripWorkspaceProvider(widget.tripId),
        (_, next) => next.whenOrNull(success: _initializeForm),
        fireImmediately: true,
      );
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
    _titleController.dispose();
    _amountController.dispose();
    _fxRateController.dispose();
    super.dispose();
  }

  void _initializeForm(TripWorkspace workspace) {
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);
    final formState = ref.read(expenseFormViewModelProvider(_formKey));
    if (formState.isInitialized) return;
    if (widget.isEditMode) {
      final expense =
          workspace.expenses.where((e) => e.id == widget.expenseId).firstOrNull;
      if (expense == null) return;
      _titleController.text = expense.title;
      _amountController.text = expense.totalAmount.toStringAsFixed(0);
      _fxRateController.text = expense.fxRate.toString();
      form.initializeForEdit(expense);
      return;
    }

    final tripDays = _getTripDays(
      workspace.trip.startDate,
      workspace.trip.endDate,
    );
    final memberIds = workspace.members.map((member) => member.id).toList();
    form.initializeForCreate(
      currency: workspace.trip.baseCurrency,
      expenseDate: _dateKey(tripDays.first),
      paidBy:
          ref.read(currentUserProvider)?.id ??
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
    if (widget.isEditMode) return;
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

  Future<void> _saveExpense() async {
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);
    final formState = ref.read(expenseFormViewModelProvider(_formKey));
    final catalog = currencyDataOrNull(ref.read(currencyCatalogProvider));
    final workspace = ref
        .read(currentUserTripWorkspaceProvider(widget.tripId))
        .maybeWhen(success: (value) => value, orElse: () => null);
    if (workspace == null || catalog == null) {
      _showSnackBar('통화 정보를 불러온 뒤 다시 시도해 주세요.');
      return;
    }

    form.beginSaving();
    try {
      final viewModel = ref.read(
        expensesViewModelProvider(widget.tripId).notifier,
      );
      late Result<void, Exception> result;
      if (formState.visibility == ExpenseVisibility.private) {
        final submission = form.validate(
          title: _titleController.text,
          amountText: _amountController.text,
          fxRateText: _fxRateController.text,
        );
        if (submission == null) {
          _showSnackBar(
            ref
                    .read(expenseFormViewModelProvider(_formKey))
                    .validationMessage ??
                '입력값을 확인해 주세요.',
          );
          return;
        }
        final currentExpense = formState.editingExpense;
        result =
            widget.isEditMode
                ? await viewModel.updateExpense(
                  expenseId: widget.expenseId!,
                  currentExpense: currentExpense!,
                  title: submission.title,
                  totalAmount: submission.totalAmount,
                  currency: submission.currency,
                  fxRate: submission.fxRate,
                  expenseDate: submission.expenseDate,
                  usage: submission.usage,
                  visibility: submission.visibility,
                )
                : await viewModel.createExpense(
                  scheduleId: widget.scheduleId,
                  title: submission.title,
                  totalAmount: submission.totalAmount,
                  currency: submission.currency,
                  fxRate: submission.fxRate,
                  expenseDate: submission.expenseDate,
                  usage: submission.usage,
                  visibility: submission.visibility,
                );
      } else {
        late GlobalCurrencyExpensePlan plan;
        try {
          plan = GlobalCurrencyExpensePlan.build(
            catalog: catalog,
            title: _titleController.text,
            amountText: _amountController.text,
            originalCurrency: formState.currency,
            baseCurrency: workspace.trip.baseCurrency,
            rateText: _fxRateController.text,
            paidBy: formState.paidBy ?? '',
            participantIds: formState.splitMemberIds,
          );
        } on Exception catch (error) {
          _showSnackBar(error.toString().replaceFirst('FormatException: ', ''));
          return;
        }
        final expenseDate = formState.expenseDate;
        if (expenseDate == null) {
          _showSnackBar('결제 일자를 선택해 주세요.');
          return;
        }
        final currentExpense = formState.editingExpense;
        final ledgers = currencyDataOrNull(
          ref.read(tripCurrencyLedgersProvider(widget.tripId)),
        );
        if (widget.isEditMode && ledgers == null) {
          _showSnackBar('통화 원장 확인이 끝난 뒤 다시 시도해 주세요.');
          return;
        }
        final ledger =
            ledgers
                ?.where((item) => item.expenseId == widget.expenseId)
                .firstOrNull;
        if (widget.isEditMode && ledger != null && currentExpense != null) {
          final changedUnsupportedField =
              plan.title != currentExpense.title ||
              expenseDate != currentExpense.expenseDate.substring(0, 10) ||
              formState.paidBy != currentExpense.paidBy ||
              formState.usage !=
                  ExpenseUsageX.fromPaymentType(currentExpense.paymentType) ||
              formState.visibility != currentExpense.visibility;
          if (changedUnsupportedField) {
            _showSnackBar('통화 원장 경비는 금액, 통화, 환율, 수혜자만 수정할 수 있습니다.');
            return;
          }
          result = await viewModel.updatePublicExpenseV2(
            expenseId: widget.expenseId!,
            currentExpense: currentExpense,
            ledger: ledger,
            plan: plan,
          );
        } else if (widget.isEditMode && currentExpense != null) {
          final submission = form.validate(
            title: _titleController.text,
            amountText: _amountController.text,
            fxRateText: _fxRateController.text,
          );
          if (submission == null) {
            _showSnackBar(
              ref
                      .read(expenseFormViewModelProvider(_formKey))
                      .validationMessage ??
                  '입력값을 확인해 주세요.',
            );
            return;
          }
          result = await viewModel.updateExpense(
            expenseId: widget.expenseId!,
            currentExpense: currentExpense,
            title: submission.title,
            totalAmount: submission.totalAmount,
            currency: submission.currency,
            fxRate: submission.fxRate,
            expenseDate: submission.expenseDate,
            usage: submission.usage,
            visibility: submission.visibility,
          );
        } else {
          result = await viewModel.createPublicExpenseV2(
            plan: plan,
            scheduleId: widget.scheduleId,
            expenseDate: expenseDate,
            usage: formState.usage,
          );
        }
      }

      result.when(
        success: (_) {
          if (mounted) {
            _showSnackBar(
              widget.isEditMode ? '경비가 수정되었습니다.' : '경비가 등록되거나 환율 초안으로 저장되었습니다.',
            );
            context.pop();
          }
        },
        failure: (e) {
          if (mounted) {
            _showSnackBar(widget.isEditMode ? '경비 수정 실패: $e' : '경비 등록 실패: $e');
          }
        },
      );
    } catch (e) {
      if (mounted) {
        _showSnackBar(widget.isEditMode ? '경비 수정 실패: $e' : '경비 등록 실패: $e');
      }
    } finally {
      if (mounted) form.endSaving();
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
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
    final currentUserId = ref.watch(currentUserProvider)?.id;
    final metrics = AdaptiveLayout.of(context);
    final hasCurrencyRepository = sl.isRegistered<CurrencyRepository>();
    final catalogAsync =
        hasCurrencyRepository ? ref.watch(currencyCatalogProvider) : null;
    final ledgersAsync =
        hasCurrencyRepository
            ? ref.watch(tripCurrencyLedgersProvider(widget.tripId))
            : null;
    final catalog =
        catalogAsync == null
            ? _fallbackCurrencyCatalog
            : currencyDataOrNull(catalogAsync) ?? _fallbackCurrencyCatalog;
    final ledgers =
        ledgersAsync == null
            ? const <ExpenseCurrencyLedger>[]
            : currencyDataOrNull(ledgersAsync) ??
                const <ExpenseCurrencyLedger>[];
    if (widget.isEditMode && !_hydratedLedgerAmount && catalog.isNotEmpty) {
      final ledger =
          ledgers
              .where((item) => item.expenseId == widget.expenseId)
              .firstOrNull;
      if (ledger != null) {
        final exponent =
            catalog
                .where((item) => item.code == ledger.originalCurrency)
                .firstOrNull
                ?.exponent;
        if (exponent != null) {
          _amountController.text = MoneyMinor.format(
            ledger.originalAmountMinor,
            exponent: exponent,
          );
          _fxRateController.text = ledger.fx.rate;
          _hydratedLedgerAmount = true;
        }
      }
    }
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
                  () => ref
                      .read(
                        currentUserTripWorkspaceProvider(
                          widget.tripId,
                        ).notifier,
                      )
                      .loadWorkspace(widget.tripId),
            ),
        success: (workspace) {
          final tripDays = _getTripDays(
            workspace.trip.startDate,
            workspace.trip.endDate,
          );
          final visibleExpense =
              workspace.expenses
                  .where((expense) => expense.id == widget.expenseId)
                  .firstOrNull;
          if (widget.isEditMode &&
              (visibleExpense == null ||
                  visibleExpense.createdBy != currentUserId)) {
            return const ExpenseNotFoundState();
          }
          if (!formState.isInitialized) {
            return Center(
              child: CircularProgressIndicator(
                color: AppColors.of(context).primary,
              ),
            );
          }

          final currentMember = workspace.members.firstWhere(
            (m) => m.id == currentUserId,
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

          return SafeArea(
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

                      // 결제자 (본인 고정)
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
                            AppAvatar(
                              avatarUrl: currentMember.avatarUrl,
                              name:
                                  currentMember.name.isNotEmpty
                                      ? currentMember.name
                                      : '나',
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
                                    currentMember.name,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.of(context).textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (formState.visibility == ExpenseVisibility.trip)
                              DropdownButton<String>(
                                value: formState.paidBy ?? currentMember.id,
                                underline: const SizedBox.shrink(),
                                items:
                                    workspace.members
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
                              workspace.members.map((member) {
                                final selected = formState.splitMemberIds
                                    .contains(member.id);
                                return FilterChip(
                                  key: ValueKey(
                                    'expense-beneficiary-${member.id}',
                                  ),
                                  selected: selected,
                                  label: Text(member.name),
                                  onSelected:
                                      (value) => form.toggleSplitMember(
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
                                    _fxRateController.text =
                                        val == workspace.trip.baseCurrency
                                            ? '1'
                                            : '';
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
                          '${workspace.trip.baseCurrency} 직접 환산율',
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
                            '1 ${formState.currency} = ? ${workspace.trip.baseCurrency}',
                          ),
                          style: AppTextStyles.bodyMedium,
                        ),
                        Gaps.h8,
                        Text(
                          '환율을 모르면 비워 두세요. 합계에서 제외되는 초안으로 저장한 뒤 확정할 수 있습니다.',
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

                      // 저장 버튼
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 56),
                          backgroundColor: AppColors.of(context).primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: AppDecorations.borderLarge,
                          ),
                        ),
                        onPressed: formState.isSaving ? null : _saveExpense,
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

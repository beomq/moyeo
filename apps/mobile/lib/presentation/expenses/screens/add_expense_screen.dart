import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';

import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_type_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_not_found_state.dart';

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
    form.initializeForCreate(
      currency: workspace.trip.baseCurrency,
      expenseDate: _dateKey(tripDays.first),
    );
  }

  Future<void> _saveExpense() async {
    final form = ref.read(expenseFormViewModelProvider(_formKey).notifier);
    final submission = form.validate(
      title: _titleController.text,
      amountText: _amountController.text,
      fxRateText: _fxRateController.text,
    );
    if (submission == null) {
      final message =
          ref.read(expenseFormViewModelProvider(_formKey)).validationMessage;
      _showSnackBar(message ?? '입력값을 확인해 주세요.');
      return;
    }

    form.beginSaving();
    try {
      final viewModel = ref.read(
        expensesViewModelProvider(widget.tripId).notifier,
      );
      late Result<void, Exception> result;
      final formState = ref.read(expenseFormViewModelProvider(_formKey));

      if (widget.isEditMode) {
        final currentExpense = formState.editingExpense;
        if (currentExpense == null) {
          _showSnackBar('경비를 찾을 수 없습니다.');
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
        result = await viewModel.createExpense(
          scheduleId: widget.scheduleId,
          title: submission.title,
          totalAmount: submission.totalAmount,
          currency: submission.currency,
          fxRate: submission.fxRate,
          expenseDate: submission.expenseDate,
          usage: submission.usage,
          visibility: submission.visibility,
        );
      }

      result.when(
        success: (_) {
          if (mounted) {
            _showSnackBar(widget.isEditMode ? '경비가 수정되었습니다.' : '경비가 등록되었습니다.');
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
                                    '결제인 (본인 자동 고정)',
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
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.s10,
                                vertical: AppSpacing.s4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.of(
                                  context,
                                ).primary.withValues(alpha: 0.1),
                                borderRadius: AppDecorations.borderMedium,
                              ),
                              child: Text(
                                '본인',
                                style: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.of(context).primary,
                                ),
                              ),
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
                        onChanged: form.selectVisibility,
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
                                    ['KRW', 'JPY', 'USD']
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
                                            ? '1.0'
                                            : switch (val) {
                                              'JPY' => '9.0',
                                              'USD' => '1350.0',
                                              'EUR' => '1450.0',
                                              _ => '1.0',
                                            };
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
                          '원화 환산 환율',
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

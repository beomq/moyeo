import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';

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
  late String _selectedCurrency;
  bool _isShared = true;
  late List<String> _selectedSplitMembers;

  String? get _currentUserId => ref.read(currentUserProvider)?.id;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.schedule.title);
    _selectedCurrency = widget.workspace.trip.baseCurrency;
    _selectedSplitMembers = widget.workspace.members.map((m) => m.id).toList();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _fxRateController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final metrics = AdaptiveLayout.of(context);
    final bottomInset = media.viewInsets.bottom;
    final maxSheetHeight =
        media.size.height - media.padding.top - AppSpacing.s24;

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
                      value: _selectedCurrency,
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
                          setState(() {
                            _selectedCurrency = val;
                            _fxRateController.text =
                                (val == 'KRW') ? '1.0' : '';
                          });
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
                      '공동 지출 (정산 대상)',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    Switch.adaptive(
                      value: _isShared,
                      activeThumbColor: colors.primary,
                      onChanged: (val) {
                        setState(() {
                          _isShared = val;
                          if (val) {
                            _selectedSplitMembers =
                                widget.workspace.members
                                    .map((m) => m.id)
                                    .toList();
                          } else {
                            _selectedSplitMembers =
                                _currentUserId != null ? [_currentUserId!] : [];
                          }
                        });
                      },
                    ),
                  ],
                ),
                if (_isShared) ...[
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
                          final isSelected = _selectedSplitMembers.contains(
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
                              setState(() {
                                if (selected) {
                                  _selectedSplitMembers.add(m.id);
                                } else {
                                  _selectedSplitMembers.remove(m.id);
                                }
                              });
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
                  onPressed: () async {
                    if (_titleController.text.trim().isEmpty) return;
                    final amount =
                        double.tryParse(_amountController.text) ?? 0.0;
                    if (amount <= 0) return;
                    final fx = double.tryParse(_fxRateController.text) ?? 1.0;

                    Navigator.pop(context);

                    final amountBase = amount * fx;

                    try {
                      final tripRepo = sl<TripRepository>();
                      final result = await tripRepo.createExpense(
                        tripId: widget.workspace.trip.id,
                        scheduleId: widget.schedule.id,
                        title: _titleController.text.trim(),
                        totalAmount: amount,
                        currency: _selectedCurrency,
                        fxRate: fx,
                        amountBase: amountBase,
                        paidBy:
                            _currentUserId ?? widget.workspace.members.first.id,
                        payerType: _isShared ? 'shared' : 'individual',
                        splitMembers: _selectedSplitMembers,
                        note: _noteController.text.trim(),
                      );
                      result.when(
                        success: (_) async {
                          await ref
                              .read(
                                tripWorkspaceViewModelProvider(
                                  widget.workspace.trip.id,
                                ).notifier,
                              )
                              .loadWorkspace(widget.workspace.trip.id);
                        },
                        failure: (error) {
                          throw error;
                        },
                      );
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text('경비 추가 실패: $e')));
                      }
                    }
                  },
                  child: Text(
                    '경비 등록',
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

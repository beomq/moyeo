import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/core/theme/app_theme.dart';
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

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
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
            const SizedBox(height: 16),
            Text(
              '연동 경비 추가',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _titleController,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
              decoration: InputDecoration(
                labelText: '지출 내용 *',
                labelStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
                filled: true,
                fillColor:
                    isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color:
                        isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200,
                    width: 1.5,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: AppColors.of(context).primary,
                    width: 1.8,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      labelText: '금액 *',
                      labelStyle: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor:
                          isDark
                              ? const Color(0xFF1E1E24)
                              : Colors.grey.shade50,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color:
                              isDark
                                  ? const Color(0xFF2E2E38)
                                  : Colors.grey.shade200,
                          width: 1.5,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color: AppColors.of(context).primary,
                          width: 1.8,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: CustomDropdownFormField<String>(
                    value: _selectedCurrency,
                    decoration: InputDecoration(
                      labelText: '통화',
                      labelStyle: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                      filled: true,
                      fillColor:
                          isDark
                              ? const Color(0xFF1E1E24)
                              : Colors.grey.shade50,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color:
                              isDark
                                  ? const Color(0xFF2E2E38)
                                  : Colors.grey.shade200,
                          width: 1.5,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    items:
                        const ['KRW', 'JPY', 'USD', 'EUR']
                            .map(
                              (c) => DropdownMenuItem(
                                value: c,
                                child: Text(
                                  c,
                                  style: TextStyle(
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
                          _fxRateController.text = (val == 'KRW') ? '1.0' : '';
                        });
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _fxRateController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: '적용 환율 (1외화 당 원화 기준)',
                labelStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
                filled: true,
                fillColor:
                    isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color:
                        isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200,
                    width: 1.5,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: AppColors.of(context).primary,
                    width: 1.8,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _noteController,
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: '메모',
                labelStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
                filled: true,
                fillColor:
                    isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color:
                        isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200,
                    width: 1.5,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: AppColors.of(context).primary,
                    width: 1.8,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '공동 지출 (정산 대상)',
                  style: TextStyle(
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
                            widget.workspace.members.map((m) => m.id).toList();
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
              const SizedBox(height: 8),
              Text(
                '함께 정산할 멤버 선택',
                style: TextStyle(fontSize: 11, color: colors.textSecondary),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children:
                    widget.workspace.members.map((m) {
                      final isSelected = _selectedSplitMembers.contains(m.id);
                      return FilterChip(
                        selected: isSelected,
                        label: Text(
                          m.name,
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                isSelected
                                    ? colors.primary
                                    : colors.textPrimary,
                            fontWeight:
                                isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                          ),
                        ),
                        selectedColor: colors.primary.withValues(alpha: 0.1),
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
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 50),
                backgroundColor: AppColors.of(context).primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () async {
                if (_titleController.text.trim().isEmpty) return;
                final amount = double.tryParse(_amountController.text) ?? 0.0;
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
                    paidBy: _currentUserId ?? widget.workspace.members.first.id,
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
              child: const Text(
                '경비 등록',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

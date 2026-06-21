import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/avatar_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';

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

  String _selectedCurrency = 'KRW';
  String? _selectedDateKey;
  String _paymentType = 'personal'; // 'personal' | 'common' | 'private'
  bool _isLoading = false;
  bool _currencyInitialized = false;

  Expense? _existingExpense;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _fxRateController.dispose();
    super.dispose();
  }

  void _initializeForEdit(TripWorkspace workspace) {
    if (_existingExpense != null) return;
    final expense =
        workspace.expenses.where((e) => e.id == widget.expenseId).firstOrNull;
    if (expense == null) return;

    _existingExpense = expense;
    _titleController.text = expense.title;
    _amountController.text = expense.totalAmount.toStringAsFixed(0);
    _fxRateController.text = expense.fxRate.toString();
    _selectedCurrency = expense.currency;
    _currencyInitialized = true;
    _selectedDateKey = expense.expenseDate.substring(0, 10);
    _paymentType = expense.paymentType;
  }

  Future<void> _saveExpense(TripWorkspace workspace) async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      _showSnackBar('지출 내용을 입력해주세요.');
      return;
    }

    final amount = double.tryParse(_amountController.text.trim()) ?? 0.0;
    if (amount <= 0) {
      _showSnackBar('올바른 금액을 입력해주세요.');
      return;
    }

    setState(() => _isLoading = true);

    final currentUserId = ref.read(currentUserProvider)?.id;
    final fx = double.tryParse(_fxRateController.text.trim()) ?? 1.0;
    final payer = currentUserId ?? workspace.members.firstOrNull?.id ?? '';
    final expenseDate =
        _selectedDateKey ?? DateTime.now().toIso8601String().substring(0, 10);

    final memo = jsonEncode({
      'payerType': _paymentType == 'common' ? 'shared' : 'individual',
      'payMethod': 'cash',
      'isDeposit': false,
      'usageType': _paymentType == 'personal' ? 'shared' : _paymentType,
      'paymentType': _paymentType,
      'splitType': 'unconfigured',
      'excludedMembers': <String>[],
      'splits': <String, double>{},
      'settledSplits': <String, bool>{},
    });

    try {
      final viewModel = ref.read(expensesViewModelProvider(widget.tripId).notifier);
      final Result<void, Exception> result;

      if (widget.isEditMode && _existingExpense != null) {
        // 기존 memo의 paymentType만 업데이트, 나머지는 유지
        String updatedMemo = memo;
        final oldNote = _existingExpense!.note;
        if (oldNote.startsWith('{') && oldNote.endsWith('}')) {
          try {
            final parsed = jsonDecode(oldNote) as Map<String, dynamic>;
            parsed['paymentType'] = _paymentType;
            parsed['payerType'] =
                _paymentType == 'common' ? 'shared' : 'individual';
            parsed['usageType'] =
                _paymentType == 'personal' ? 'shared' : _paymentType;
            updatedMemo = jsonEncode(parsed);
          } catch (_) {}
        }

        result = await viewModel.updateExpense(
          expenseId: widget.expenseId!,
          title: title,
          totalAmount: amount,
          currency: _selectedCurrency,
          fxRate: fx,
          expenseDate: expenseDate,
          memo: updatedMemo,
          usageType: _paymentType == 'personal' ? 'shared' : _paymentType,
        );
      } else {
        result = await viewModel.createExpense(
          scheduleId: widget.scheduleId,
          title: title,
          totalAmount: amount,
          currency: _selectedCurrency,
          fxRate: fx,
          paidBy: payer,
          expenseDate: expenseDate,
          memo: memo,
          usageType: _paymentType == 'personal' ? 'shared' : _paymentType,
          currentUserId: currentUserId,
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
      if (mounted) setState(() => _isLoading = false);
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

  Widget _buildTypeCard({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    String? badgeText,
  }) {
    final isSelected = _paymentType == value;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: () => setState(() => _paymentType = value),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161619) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.primary : Colors.grey.shade200,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: iconColor, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (badgeText != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badgeText,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Icon(Icons.check_circle, color: AppColors.primary)
            else
              Icon(Icons.radio_button_unchecked, color: Colors.grey.shade300),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDeco(String hintText, {Widget? prefix}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      filled: true,
      fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
      hintText: hintText,
      hintStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      prefix: prefix,
    );
  }

  String _typeDescription(String paymentType) {
    switch (paymentType) {
      case 'personal':
        return '내가 먼저 내고, 나중에 동행들과 분담합니다.';
      case 'common':
        return '홈 화면에 누적된 모임 공금 잔액에서 즉시 차감됩니다.';
      case 'private':
        return '개인 물품 구입용. 남들에게 안 보이며 정산에서도 100% 빠집니다.';
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentUserId = ref.watch(currentUserProvider)?.id;

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      appBar: AppBar(
        backgroundColor: AppColors.of(context).background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          widget.isEditMode ? '지출 수정' : '지출 기록',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: workspaceState.when(
        initial:
            () => const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
        loading:
            () => const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
        error: (msg) => Center(child: Text(msg)),
        success: (workspace) {
          if (widget.isEditMode) _initializeForEdit(workspace);

          if (!_currencyInitialized && !widget.isEditMode) {
            _selectedCurrency = workspace.trip.baseCurrency;
            _fxRateController.text = '1.0';
            _currencyInitialized = true;
          }
          final tripDays = _getTripDays(
            workspace.trip.startDate,
            workspace.trip.endDate,
          );
          if (_selectedDateKey == null && tripDays.isNotEmpty) {
            _selectedDateKey = _dateKey(tripDays.first);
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
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 안내 배너
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 18,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '본인 결제 및 정산 유형 완전 분화',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '다른 동행인에게 공유하지 않고, 나만의 개인 여행 예산 가계부로 남기고 싶은 쇼핑 내역은 세 번째 버튼을 골라보세요!',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 결제자 (본인 고정)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF161619) : Colors.white,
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
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: AppColors.primary.withAlpha(20),
                          backgroundImage:
                              currentMember.avatarUrl != null &&
                                      getAvatarUrl(
                                        currentMember.avatarUrl!,
                                      ).isNotEmpty
                                  ? NetworkImage(
                                    getAvatarUrl(currentMember.avatarUrl!),
                                  )
                                  : null,
                          child:
                              currentMember.avatarUrl == null ||
                                      getAvatarUrl(
                                        currentMember.avatarUrl!,
                                      ).isEmpty
                                  ? Text(
                                    currentMember.name.isNotEmpty
                                        ? currentMember.name.substring(0, 1)
                                        : '나',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.primary,
                                    ),
                                  )
                                  : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '결제인 (본인 자동 고정)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                currentMember.name,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            '범석',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // 지출 성격 선택
                  const Text(
                    '지출 성격 선택',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildTypeCard(
                    value: 'personal',
                    title: '함께 정산할 지출',
                    subtitle: '내가 먼저 내고, 나중에 동행들과 분담합니다.',
                    icon: Icons.account_balance_wallet_outlined,
                    iconColor: AppColors.primary,
                    bgColor: AppColors.primary.withValues(alpha: 0.1),
                  ),
                  _buildTypeCard(
                    value: 'common',
                    title: '공금 예산에서 지출',
                    subtitle: '홈 화면에 누적된 모임 공금 잔액에서 즉시 차감됩니다.',
                    icon: Icons.paid_outlined,
                    iconColor: Colors.orange,
                    bgColor: Colors.orange.withValues(alpha: 0.1),
                  ),
                  _buildTypeCard(
                    value: 'private',
                    title: '개인 전용 지출',
                    subtitle: '개인 물품 구입용. 남들에게 안 보이며 정산에서도 100% 빠집니다.',
                    icon: Icons.lock_outline,
                    iconColor: Colors.amber.shade700,
                    bgColor: Colors.amber.withValues(alpha: 0.1),
                    badgeText: '나만 보기',
                  ),
                  const SizedBox(height: 24),

                  // 선택된 유형 설명
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF1E1E24)
                              : const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.lightbulb_outline,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _typeDescription(_paymentType),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // 지출 내용
                  const Text(
                    '지출 내용',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _titleController,
                    decoration: _inputDeco('예: 홍대지 저녁 식사, 택시비'),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 금액 및 통화
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '지출 금액',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _amountController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: _inputDeco('금액을 입력하세요'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 1,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '통화',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            CustomDropdownFormField<String>(
                              value: _selectedCurrency,
                              decoration: _inputDeco(''),
                              items:
                                  [
                                        'KRW',
                                        'JPY',
                                        'USD',
                                        'EUR',
                                        'CNY',
                                        'TWD',
                                        'THB',
                                      ]
                                      .map(
                                        (c) => DropdownMenuItem(
                                          value: c,
                                          child: Text(
                                            c == 'KRW'
                                                ? 'KRW (₩)'
                                                : c == 'JPY'
                                                ? 'JPY (¥)'
                                                : c,
                                            style: const TextStyle(
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() {
                                    _selectedCurrency = val;
                                    if (val == workspace.trip.baseCurrency) {
                                      _fxRateController.text = '1.0';
                                    } else {
                                      _fxRateController.text = switch (val) {
                                        'JPY' => '9.0',
                                        'USD' => '1350.0',
                                        'EUR' => '1450.0',
                                        _ => '1.0',
                                      };
                                    }
                                  });
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 환율
                  if (_selectedCurrency != workspace.trip.baseCurrency) ...[
                    const Text(
                      '원화 환산 환율',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _fxRateController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: _inputDeco(
                        '1 $_selectedCurrency = ? ${workspace.trip.baseCurrency}',
                      ),
                      style: const TextStyle(fontSize: 15),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 결제일
                  const Text(
                    '결제 일자',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  CustomDropdownFormField<String>(
                    value: _selectedDateKey,
                    decoration: _inputDeco(''),
                    items:
                        tripDays.map((d) {
                          final label =
                              '${d.month}/${d.day} (${_weekdayKo(d)})';
                          return DropdownMenuItem(
                            value: _dateKey(d),
                            child: Text(
                              label,
                              style: const TextStyle(fontSize: 13),
                            ),
                          );
                        }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedDateKey = val);
                      }
                    },
                  ),
                  const SizedBox(height: 24),

                  // 하단 안내
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF1E1E24)
                              : const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.lock_outline,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _paymentType == 'private'
                                ? '정밀 보안: 이 경비는 동행인에게 노출되지 않으며, 나의 개인 여행 예산 가계부에만 기록됩니다.'
                                : '균등 1/N로 우선 등록되며, 세부 개별 정산 및 멤버 제외는 등록 후 리스트 상세페이지에서 변경할 수 있습니다.',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // 저장 버튼
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 56),
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed:
                        _isLoading ? null : () => _saveExpense(workspace),
                    child:
                        _isLoading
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
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: Colors.white,
                              ),
                            ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/util/ocr_parser.dart';
import '../../../core/util/avatar_helper.dart';
import '../../../data/models/trip_models.dart';
import '../viewmodels/trip_workspace_viewmodel.dart';
import '../viewmodels/trip_workspace_state.dart';
import '../../common_widgets/custom_dropdown.dart';

class AddExpenseScreen extends ConsumerStatefulWidget {
  final String tripId;
  final String? scheduleId; // optional schedule link

  const AddExpenseScreen({super.key, required this.tripId, this.scheduleId});

  @override
  ConsumerState<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends ConsumerState<AddExpenseScreen> {
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final _fxRateController = TextEditingController(text: "1.0");
  final _noteController = TextEditingController();
  final _ocrTextController = TextEditingController();

  String _selectedCurrency = 'KRW';
  String? _selectedPayerId;
  String? _selectedDateKey; // YYYY-MM-DD
  String _activeTab = 'standard'; // 'standard', 'deposit', 'ocr'
  bool _isShared = true; // 공금 vs 개인돈

  // 결제 구분 / 지출 용도 드롭다운 상태
  String _payerType = 'individual'; // 'individual' (개인돈), 'shared' (공금)
  String _usageType =
      'shared'; // 'shared' (공동 용도 (정산 대상)), 'individual' (개인 용도)

  String? _currentUserId;

  @override
  void initState() {
    super.initState();
    _currentUserId = Supabase.instance.client.auth.currentUser?.id;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _fxRateController.dispose();
    _noteController.dispose();
    _ocrTextController.dispose();
    super.dispose();
  }

  InputDecoration _inputDeco(String hintText, {Widget? prefix}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      filled: true,
      fillColor: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
      hintText: hintText,
      hintStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      prefix: prefix,
    );
  }

  Widget _buildSegmentButton(String tabValue, String label) {
    final isSelected = _activeTab == tabValue;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _activeTab = tabValue;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color:
                isSelected
                    ? (isDark ? const Color(0xFF161619) : Colors.white)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow:
                isSelected
                    ? [
                      BoxShadow(
                        color:
                            isDark
                                ? Colors.black26
                                : Colors.black.withOpacity(0.05),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ]
                    : [],
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color:
                    isSelected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _saveExpense(TripWorkspace workspace) async {
    final title = _titleController.text.trim();
    if (title.isEmpty && _activeTab != 'ocr') {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('지출 내용을 입력해주세요.')));
      return;
    }

    final amount = double.tryParse(_amountController.text.trim()) ?? 0.0;
    if (amount <= 0 && _activeTab != 'ocr') {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('올바른 금액을 입력해주세요.')));
      return;
    }

    final client = Supabase.instance.client;
    final fx = double.tryParse(_fxRateController.text.trim()) ?? 1.0;
    final amountBase = amount * fx;

    try {
      final payer =
          _selectedPayerId ?? _currentUserId ?? workspace.members.first.id;
      final expenseDate =
          _selectedDateKey ?? DateTime.now().toIso8601String().substring(0, 10);

      // note 필드 내에 구조화된 JSON 저장
      final structuredNote = jsonEncode({
        'memo': _noteController.text.trim(),
        'payerType': _payerType, // 'individual' or 'shared'
        'payMethod': 'cash',
        'isDeposit': _activeTab == 'deposit',
        'usageType': _usageType, // 'shared' (공동용도) or 'individual' (개인용도)
      });

      await client.from('expenses').insert({
        'trip_id': widget.tripId,
        'schedule_id': widget.scheduleId,
        'title': title,
        'total_amount': amount,
        'currency': _selectedCurrency,
        'fx_rate': fx,
        'amount_base': amountBase,
        'paid_by': payer,
        'payer_type': _payerType,
        'is_deposit': _activeTab == 'deposit',
        'split_members': [], // 정산은 나중에 하므로 등록 시에는 비움
        'note': structuredNote,
        'split_type': 'equal',
        'pay_method': 'cash',
        'expense_date': expenseDate,
        'created_by': _currentUserId,
        'settlement_status': 'unsplit', // 기본 정산 전 상태 고정
      });

      await ref
          .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
          .loadWorkspace(widget.tripId, includePhotos: false);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('경비가 정상 등록되었습니다.')));
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('경비 등록 실패: $e')));
      }
    }
  }

  // DateTime 요일 구하기
  String _weekdayKo(DateTime date) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    return weekdays[date.weekday - 1];
  }

  // 시작일부터 종료일까지 DateTime 리스트 생성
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

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: AppColors.of(context).background,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            icon: const Icon(
              Icons.close,
              color: AppColors.textPrimary,
              size: 24,
            ),
            onPressed: () => context.pop(),
          ),
          const SizedBox(width: 12),
        ],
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
          // 상태 초기화
          if (_selectedPayerId == null) {
            _selectedPayerId = _currentUserId ?? workspace.members.first.id;
          }
          if (_selectedCurrency == 'KRW' &&
              workspace.trip.baseCurrency != 'KRW') {
            _selectedCurrency = workspace.trip.baseCurrency;
          }
          final tripDays = _getTripDays(
            workspace.trip.startDate,
            workspace.trip.endDate,
          );
          if (_selectedDateKey == null && tripDays.isNotEmpty) {
            _selectedDateKey = _dateKey(tripDays.first);
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.account_balance_wallet,
                        color: AppColors.primary,
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '새 내역 등록',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // 슬라이딩 세그먼트 토글
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF1E1E24)
                              : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        _buildSegmentButton('standard', '일반 지출'),
                        _buildSegmentButton('ocr', '영수증 OCR'),
                        _buildSegmentButton('deposit', '회비 충전'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  if (_activeTab == 'ocr') ...[
                    const Text(
                      '영수증 텍스트를 붙여넣고 영수증 분석을 시도해 보세요.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _ocrTextController,
                      maxLines: 5,
                      decoration: _inputDeco('영수증 텍스트 입력...'),
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _ocrTextController.text =
                                  "마트 쇼핑\n2026年6月20日\n合計 ¥4,200";
                            });
                          },
                          child: const Text(
                            '데모 영수증 입력',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.analytics_outlined, size: 16),
                          label: const Text(
                            '영수증 분석',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          onPressed: () {
                            final rawText = _ocrTextController.text.trim();
                            if (rawText.isEmpty) return;

                            final result = OcrParser.parseReceiptOcrText(
                              rawText,
                            );

                            setState(() {
                              if (result.storeName != null) {
                                _titleController.text = result.storeName!;
                              }
                              if (result.totalAmount != null) {
                                _amountController.text = result.totalAmount!
                                    .toStringAsFixed(0);
                              }
                              _noteController.text = "OCR 원문:\n$rawText";
                              _activeTab = 'standard'; // 분석 후 지출 기록 탭으로 자동 이동
                            });

                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('영수증 분석 완료! 데이터를 확인해 주세요.'),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],

                  const Text(
                    '연동할 일정 장소 (선택)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  CustomDropdownFormField<String?>(
                    value: widget.scheduleId,
                    decoration: _inputDeco(''),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          '일정에 없는 지출 (공동 경비)',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      ...workspace.schedules
                          .where((s) => s.status == 'confirmed')
                          .map(
                            (s) => DropdownMenuItem<String?>(
                              value: s.id,
                              child: Text(
                                '[${s.startAt.substring(5, 10)}] ${s.title}',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                    ],
                    onChanged: (val) {
                      // schedule_id 매핑 처리
                    },
                  ),
                  const SizedBox(height: 16),

                  const Text(
                    '지출 내용 (경비 제목)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _titleController,
                    decoration: _inputDeco('예: 택시비, 마트 쇼핑'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 지출 금액 및 통화 종류 가로 정렬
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
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _amountController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: _inputDeco('예: 4,200'),
                              style: const TextStyle(
                                fontSize: 14,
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
                              '통화 종류',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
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
                                            c,
                                            style: const TextStyle(
                                              fontSize: 12,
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
                                      _fxRateController.text = "1.0";
                                    } else {
                                      if (val == "JPY") {
                                        _fxRateController.text = "9.0";
                                      } else if (val == "USD") {
                                        _fxRateController.text = "1350.0";
                                      } else if (val == "EUR") {
                                        _fxRateController.text = "1450.0";
                                      } else {
                                        _fxRateController.text = "1.0";
                                      }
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

                  if (_selectedCurrency != workspace.trip.baseCurrency) ...[
                    Text(
                      '원화 환산 환율 (1 $_selectedCurrency = ? 원)',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _fxRateController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: _inputDeco('환율 입력'),
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 결제자 및 결제 일자 가로 정렬
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _activeTab == 'deposit' ? '입금자' : '결제자',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            CustomDropdownFormField<String>(
                              value: _selectedPayerId,
                              decoration: _inputDeco(''),
                              items:
                                  workspace.members
                                      .map(
                                        (m) => DropdownMenuItem(
                                          value: m.id,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              CircleAvatar(
                                                radius: 12,
                                                backgroundColor: AppColors
                                                    .primary
                                                    .withAlpha(20),
                                                backgroundImage:
                                                    m.avatarUrl != null &&
                                                            getAvatarUrl(
                                                              m.avatarUrl!,
                                                            ).isNotEmpty
                                                        ? NetworkImage(
                                                          getAvatarUrl(
                                                            m.avatarUrl!,
                                                          ),
                                                        )
                                                        : null,
                                                child:
                                                    m.avatarUrl == null ||
                                                            getAvatarUrl(
                                                              m.avatarUrl!,
                                                            ).isEmpty
                                                        ? Text(
                                                          m.name.isNotEmpty
                                                              ? m.name
                                                                  .substring(
                                                                    0,
                                                                    1,
                                                                  )
                                                              : 'M',
                                                          style: const TextStyle(
                                                            fontSize: 8,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color:
                                                                AppColors
                                                                    .primary,
                                                          ),
                                                        )
                                                        : null,
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                m.name,
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() {
                                    _selectedPayerId = val;
                                  });
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '결제 일자',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            CustomDropdownFormField<String>(
                              value: _selectedDateKey,
                              decoration: _inputDeco(''),
                              items:
                                  tripDays.map((d) {
                                    final label =
                                        "${d.month}/${d.day} (${_weekdayKo(d)})";
                                    return DropdownMenuItem(
                                      value: _dateKey(d),
                                      child: Text(
                                        label,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    );
                                  }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() {
                                    _selectedDateKey = val;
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

                  if (_activeTab == 'standard') ...[
                    // 결제 구분
                    const Text(
                      '결제 구분',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    CustomDropdownFormField<String>(
                      value: _payerType,
                      decoration: _inputDeco(''),
                      items: const [
                        DropdownMenuItem(
                          value: 'individual',
                          child: Text('개인돈', style: TextStyle(fontSize: 13)),
                        ),
                        DropdownMenuItem(
                          value: 'shared',
                          child: Text('공금', style: TextStyle(fontSize: 13)),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _payerType = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 16),

                    // 지출 용도
                    const Text(
                      '지출 용도',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    CustomDropdownFormField<String>(
                      value: _usageType,
                      decoration: _inputDeco(''),
                      items: const [
                        DropdownMenuItem(
                          value: 'shared',
                          child: Text(
                            '공동 용도 (정산 대상)',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'individual',
                          child: Text('개인 용도', style: TextStyle(fontSize: 13)),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _usageType = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                  ],

                  const Text(
                    '메모',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteController,
                    maxLines: 3,
                    decoration: _inputDeco('지출처, 영수증 번호 등 메모...'),
                    style: const TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 32),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 54),
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => _saveExpense(workspace),
                    child: const Text(
                      '등록 완료',
                      style: TextStyle(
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

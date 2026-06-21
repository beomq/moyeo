import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/settlement_helper.dart';
import '../../../../core/util/ocr_parser.dart';
import '../../viewmodels/trip_workspace_viewmodel.dart';
import '../../viewmodels/trip_dashboard_viewmodel.dart';
import '../../../../core/util/avatar_helper.dart';
import '../../../../core/util/currency_util.dart';
import '../../../common_widgets/custom_dropdown.dart';

class TripExpensesTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripExpensesTab({super.key, required this.workspace});

  @override
  ConsumerState<TripExpensesTab> createState() => _TripExpensesTabState();
}

class _TripExpensesTabState extends ConsumerState<TripExpensesTab> {
  String? _currentUserId;
  late String _currentUserRole;
  late bool _isViewer;
  String _activeTab = 'all'; // 'all', 'unsplit', 'unsettled', 'settled'

  @override
  void initState() {
    super.initState();
    _currentUserId = Supabase.instance.client.auth.currentUser?.id;
    _updateRoles();
  }

  Future<void> _settleAllExpenses() async {
    final client = Supabase.instance.client;
    final unsplitExpenses =
        widget.workspace.expenses
            .where(
              (e) =>
                  !e.isDeposit &&
                  (e.settlementStatus ?? 'unsplit') == 'unsplit',
            )
            .toList();
    if (unsplitExpenses.isEmpty) return;

    try {
      final confirm = await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: const Text('묶어서 정산 시작'),
              content: Text(
                '아직 정산되지 않은 경비 ${unsplitExpenses.length}건에 대해 정산을 시작하시겠습니까?\n정산 요청 후 멤버들에게 알림이 전송됩니다.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('취소'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('확인'),
                ),
              ],
            ),
      );
      if (confirm != true) return;

      final expenseIds = unsplitExpenses.map((e) => e.id).toList();

      // 1. expenses 테이블의 settlement_status를 'unsettled'로 업데이트
      await client
          .from('expenses')
          .update({'settlement_status': 'unsettled'})
          .inFilter('id', expenseIds);

      // 2. 각 정산 송금 대상자들에게 알림 전송 (정산 요청 알림)
      final balances = summarizeBalances(
        widget.workspace.expenses,
        widget.workspace.members,
      );
      final transfers = buildSettlementTransfers(balances);
      for (final t in transfers) {
        if (t.amount > 0) {
          final senderName = _getMemberName(t.toUserId);
          await client.from('notifications').insert({
            'user_id': t.fromUserId,
            'trip_id': widget.workspace.trip.id,
            'title': '정산 요청 알림 💸',
            'body':
                '$senderName님이 정산 송금을 요청했습니다: ${_currencySymbol(widget.workspace.trip.baseCurrency)} ${t.amount.toStringAsFixed(0)}원',
            'type': 'settlement',
            'dedupe_key':
                'settlement:${widget.workspace.trip.id}:${t.fromUserId}:${DateTime.now().millisecondsSinceEpoch}',
          });
        }
      }

      // 3. 워크스페이스 리로드
      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('정산 요청이 완료되었습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('정산 요청 실패: $e')));
      }
    }
  }

  @override
  void didUpdateWidget(covariant TripExpensesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace != widget.workspace) {
      _currentUserId = Supabase.instance.client.auth.currentUser?.id;
      _updateRoles();
    }
  }

  void _updateRoles() {
    final member = widget.workspace.members.firstWhere(
      (m) => m.id == _currentUserId,
      orElse:
          () => TripMember(
            id: _currentUserId ?? '',
            name: '사용자',
            role: 'viewer',
            status: 'accepted',
          ),
    );
    _currentUserRole = member.role;
    _isViewer = _currentUserRole == 'viewer';
  }

  String _parseNoteDisplay(String note) {
    if (note.isEmpty) return '';
    var current = note.trim();
    current = current.replaceAll(
      RegExp(r'^[\s\uFEFF\u200B-\u200D]+|[\s\uFEFF\u200B-\u200D]+$'),
      '',
    );

    if (current.startsWith('{') || current.startsWith('[')) {
      try {
        final parsed = jsonDecode(current);
        if (parsed is Map) {
          final memoVal = parsed['memo'] ?? parsed['note'];
          // memo/note 키가 없으면 표시할 메모가 없는 것 → 원본 JSON 노출 방지
          return memoVal?.toString() ?? '';
        }
        // JSON이지만 Map이 아님 → 표시할 메모 없음
        return '';
      } catch (_) {
        final memoMatch = RegExp(r'"memo"\s*:\s*"(.*?)"').firstMatch(current);
        if (memoMatch != null && memoMatch.groupCount >= 1) {
          return memoMatch.group(1) ?? '';
        }
        final noteMatch = RegExp(r'"note"\s*:\s*"(.*?)"').firstMatch(current);
        if (noteMatch != null && noteMatch.groupCount >= 1) {
          return noteMatch.group(1) ?? '';
        }
        // JSON처럼 보이나 memo를 못 찾음 → 원본 JSON 노출 대신 빈 문자열
        return '';
      }
    }
    return current;
  }

  bool _isRequestDeposit(String note) {
    if (note.isEmpty) return false;
    var current = note.trim();
    current = current.replaceAll(
      RegExp(r'^[\s\uFEFF\u200B-\u200D]+|[\s\uFEFF\u200B-\u200D]+$'),
      '',
    );
    for (int i = 0; i < 5; i++) {
      if (!current.startsWith('{') && !current.startsWith('[')) {
        break;
      }
      try {
        final parsed = jsonDecode(current);
        if (parsed is Map) {
          return parsed['isRequest'] == true;
        } else if (parsed is String) {
          current = parsed.trim().replaceAll(
            RegExp(r'^[\s\uFEFF\u200B-\u200D]+|[\s\uFEFF\u200B-\u200D]+$'),
            '',
          );
        } else {
          break;
        }
      } catch (_) {
        break;
      }
    }
    return false;
  }

  String _getRequestStatus(String note) {
    if (note.startsWith('{') && note.endsWith('}')) {
      try {
        final parsed = jsonDecode(note);
        return parsed['requestStatus'] ?? 'pending';
      } catch (_) {}
    }
    return 'pending';
  }

  String _getTreasurerId() {
    String treasurerId = "";
    try {
      if (widget.workspace.trip.description.startsWith("{")) {
        final parsed = jsonDecode(widget.workspace.trip.description);
        treasurerId = parsed['treasurerId'] ?? "";
      }
    } catch (_) {}

    if (treasurerId.isEmpty) {
      final owner = widget.workspace.members.firstWhere(
        (m) => m.role == 'owner',
        orElse:
            () =>
                widget.workspace.members.isNotEmpty
                    ? widget.workspace.members.first
                    : TripMember(
                      id: '',
                      name: '',
                      role: 'owner',
                      status: 'accepted',
                    ),
      );
      treasurerId = owner.id;
    }
    return treasurerId;
  }

  Future<void> _updateDepositStatus(
    String expenseId,
    String oldNote,
    String newStatus,
  ) async {
    final client = Supabase.instance.client;
    String newNote = oldNote;
    if (oldNote.startsWith('{') && oldNote.endsWith('}')) {
      try {
        final parsed = jsonDecode(oldNote) as Map<String, dynamic>;
        parsed['requestStatus'] = newStatus;
        newNote = jsonEncode(parsed);
      } catch (_) {}
    }

    try {
      await client
          .from('expenses')
          .update({'memo': newNote})
          .eq('id', expenseId);

      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('상태 업데이트 실패: $e')));
      }
    }
  }

  Future<void> _sendDepositReminder(
    String targetUserId,
    double amount,
    String noteTitle,
  ) async {
    final client = Supabase.instance.client;
    final senderId = _currentUserId;
    if (senderId == null) return;

    try {
      final senderData =
          await client
              .from('profiles')
              .select('name')
              .eq('id', senderId)
              .maybeSingle();
      final senderName = senderData?['name'] ?? '총무';

      await client.from('notifications').insert({
        'user_id': targetUserId,
        'trip_id': widget.workspace.trip.id,
        'title': '공금 회비 납부 요청 💰',
        'body':
            '$senderName님이 회비 ${amount.toStringAsFixed(0)}원 납부를 요청했습니다: "$noteTitle"',
        'type': 'deposit_request',
        'dedupe_key':
            'deposit_request:${widget.workspace.trip.id}:$targetUserId:${DateTime.now().millisecondsSinceEpoch}',
      });

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('납부 요청 알림이 전송되었습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('알림 전송 실패: $e')));
      }
    }
  }

  String _getMemberName(String userId) {
    final member =
        widget.workspace.members.where((m) => m.id == userId).firstOrNull;
    return member?.name ?? '알 수 없는 멤버';
  }

  String _currencySymbol(String currency) {
    return currency == "JPY"
        ? "¥"
        : currency == "USD"
        ? "\$"
        : "₩";
  }

  // Add Expense Dialog Sheet
  void _showAddExpenseSheet() {
    final titleController = TextEditingController();
    final amountController = TextEditingController();
    final fxRateController = TextEditingController(text: "1.0");
    final noteController = TextEditingController();
    final ocrTextController = TextEditingController();

    String selectedCurrency = widget.workspace.trip.baseCurrency;
    String selectedPayerId =
        _currentUserId ?? widget.workspace.members.first.id;
    String activeTab = "standard"; // "standard", "deposit", "ocr"
    bool isShared = true; // default shared budget

    // target split members (default all members)
    List<String> selectedSplitMembers =
        widget.workspace.members.map((m) => m.id).toList();

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder:
          (context) => StatefulBuilder(
            builder: (context, setModalState) {
              // 프리미엄 인풋 스타일 데코레이터
              InputDecoration inputDeco(String label, {Widget? prefix}) {
                return InputDecoration(
                  filled: true,
                  fillColor:
                      isDark
                          ? const Color(0xFF1E1E24)
                          : const Color(0xFFF9FAFB),
                  labelText: label,
                  labelStyle: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 1.5,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  prefix: prefix,
                );
              }

              // 세그먼트 버튼 생성 헬퍼
              Widget buildSegmentButton(String tabValue, String label) {
                final isSelected = activeTab == tabValue;
                return Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setModalState(() {
                        activeTab = tabValue;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color:
                            isSelected
                                ? (isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.white)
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
                            fontSize: 12,
                            fontWeight:
                                isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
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

              // 공금/개인 세그먼트 버튼 생성 헬퍼
              Widget buildToggleSegment(bool value, String label) {
                final isSelected = isShared == value;
                return Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setModalState(() {
                        isShared = value;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color:
                            isSelected
                                ? (isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.white)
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
                            fontSize: 12,
                            fontWeight:
                                isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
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

              return Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                  left: 24,
                  right: 24,
                  top: 12,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 상단 드래그 핸들
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '경비 추가',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF1F5F9),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close,
                                size: 18,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // 슬라이딩 세그먼트 토글
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            buildSegmentButton('standard', '지출 기록'),
                            buildSegmentButton('deposit', '회비 입금'),
                            buildSegmentButton('ocr', '영수증 OCR'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (activeTab == 'ocr') ...[
                        const Text(
                          '영수증 텍스트를 붙여넣거나 데모 텍스트를 입력해 보세요.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: ocrTextController,
                          maxLines: 5,
                          decoration: inputDeco('영수증 텍스트 입력'),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: () {
                                setModalState(() {
                                  ocrTextController.text =
                                      "츠타 라멘\n2026年4月11日\n小計 9,100\n合計 ¥9,600";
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
                              icon: const Icon(
                                Icons.analytics_outlined,
                                size: 16,
                              ),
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
                              ),
                              onPressed: () {
                                final rawText = ocrTextController.text.trim();
                                if (rawText.isEmpty) return;

                                final result = OcrParser.parseReceiptOcrText(
                                  rawText,
                                );

                                setModalState(() {
                                  if (result.storeName != null) {
                                    titleController.text = result.storeName!;
                                  }
                                  if (result.totalAmount != null) {
                                    amountController.text = result.totalAmount!
                                        .toStringAsFixed(0);
                                  }
                                  noteController.text = "OCR 원문:\n$rawText";
                                  activeTab =
                                      'standard'; // 분석 후 지출 기록 탭으로 자동 이동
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
                      ] else ...[
                        TextField(
                          controller: titleController,
                          decoration: inputDeco('내역 제목 *'),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: amountController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: inputDeco('금액 *'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 1,
                              child: CustomDropdownFormField<String>(
                                value: selectedCurrency,
                                decoration: inputDeco('통화'),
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
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setModalState(() {
                                      selectedCurrency = val;
                                      if (val ==
                                          widget.workspace.trip.baseCurrency) {
                                        fxRateController.text = "1.0";
                                      } else {
                                        if (val == "JPY") {
                                          fxRateController.text = "9.0";
                                        } else if (val == "USD") {
                                          fxRateController.text = "1350.0";
                                        } else if (val == "EUR") {
                                          fxRateController.text = "1450.0";
                                        } else {
                                          fxRateController.text = "1.0";
                                        }
                                      }
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // FxRate if currency is different
                        if (selectedCurrency !=
                            widget.workspace.trip.baseCurrency) ...[
                          TextField(
                            controller: fxRateController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: inputDeco(
                              '원화 환산 환율 (1 $selectedCurrency = ? 원)',
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        // Paid By select
                        CustomDropdownFormField<String>(
                          value: selectedPayerId,
                          decoration: inputDeco(
                            activeTab == 'deposit' ? '입금자 *' : '결제자 *',
                          ),
                          items:
                              widget.workspace.members
                                  .map(
                                    (m) => DropdownMenuItem(
                                      value: m.id,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          CircleAvatar(
                                            radius: 12,
                                            backgroundColor: AppColors.primary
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
                                                          ? m.name.substring(
                                                            0,
                                                            1,
                                                          )
                                                          : 'M',
                                                      style: const TextStyle(
                                                        fontSize: 8,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color:
                                                            AppColors.primary,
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
                              setModalState(() {
                                selectedPayerId = val;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (activeTab == 'standard') ...[
                        // Shared Budget vs Personal Budget toggle
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              buildToggleSegment(true, '공금에서 지출'),
                              buildToggleSegment(false, '개인 정산 지출'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        // Split members selection
                        const Text(
                          '정산 대상 멤버 선택',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        // 프리미엄 아바타 카드 리스트
                        Column(
                          children:
                              widget.workspace.members.map((m) {
                                final isChecked = selectedSplitMembers.contains(
                                  m.id,
                                );
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  decoration: BoxDecoration(
                                    color:
                                        isChecked
                                            ? AppColors.primary.withOpacity(
                                              0.03,
                                            )
                                            : Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color:
                                          isChecked
                                              ? AppColors.primary
                                              : Colors.grey.shade200,
                                      width: isChecked ? 1.5 : 1,
                                    ),
                                  ),
                                  child: ListTile(
                                    onTap: () {
                                      setModalState(() {
                                        if (isChecked) {
                                          selectedSplitMembers.remove(m.id);
                                        } else {
                                          selectedSplitMembers.add(m.id);
                                        }
                                      });
                                    },
                                    leading: CircleAvatar(
                                      radius: 18,
                                      backgroundColor: AppColors.primary
                                          .withOpacity(0.1),
                                      backgroundImage:
                                          m.avatarUrl != null &&
                                                  getAvatarUrl(
                                                    m.avatarUrl!,
                                                  ).isNotEmpty
                                              ? NetworkImage(
                                                getAvatarUrl(m.avatarUrl!),
                                              )
                                              : null,
                                      child:
                                          m.avatarUrl == null ||
                                                  getAvatarUrl(
                                                    m.avatarUrl!,
                                                  ).isEmpty
                                              ? Text(
                                                m.name.isNotEmpty
                                                    ? m.name.substring(0, 1)
                                                    : 'M',
                                                style: const TextStyle(
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 12,
                                                ),
                                              )
                                              : null,
                                    ),
                                    title: Text(
                                      m.name,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textPrimary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: Icon(
                                      isChecked
                                          ? Icons.check_circle
                                          : Icons.radio_button_unchecked,
                                      color:
                                          isChecked
                                              ? AppColors.primary
                                              : Colors.grey.shade300,
                                    ),
                                  ),
                                );
                              }).toList(),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: noteController,
                        decoration: inputDeco('메모 / 상세 정보'),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () async {
                          if (titleController.text.trim().isEmpty) return;
                          final amount =
                              double.tryParse(amountController.text) ?? 0.0;
                          if (amount <= 0) return;
                          final fx =
                              double.tryParse(fxRateController.text) ?? 1.0;
                          final isDeposit = activeTab == 'deposit';

                          String finalNote = noteController.text.trim();
                          if (isDeposit) {
                            finalNote = jsonEncode({
                              'note': finalNote.isEmpty ? '회비 납부' : finalNote,
                              'payerType': 'shared',
                              'payMethod': 'cash',
                              'isDeposit': true,
                            });
                          }

                          Navigator.pop(context);
                          await _addExpense(
                            title: titleController.text.trim(),
                            totalAmount: amount,
                            currency: selectedCurrency,
                            fxRate: fx,
                            paidBy: selectedPayerId,
                            payerType:
                                isDeposit
                                    ? 'deposit'
                                    : (isShared ? 'shared' : 'individual'),
                            isDeposit: isDeposit,
                            splitMembers:
                                isDeposit
                                    ? [selectedPayerId]
                                    : selectedSplitMembers,
                            note: finalNote,
                          );
                        },
                        child: const Text(
                          '완료',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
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

  void _showEditExpenseSheet(Expense item) {
    final titleController = TextEditingController(text: item.title);
    final amountController = TextEditingController(
      text: item.totalAmount.toStringAsFixed(0),
    );
    final fxRateController = TextEditingController(
      text: item.fxRate.toString(),
    );
    final noteController = TextEditingController(
      text: _parseNoteDisplay(item.note),
    );

    String selectedCurrency = item.currency;
    String selectedPayerId = item.paidBy;
    bool isDeposit = item.isDeposit;
    bool isShared = item.payerType == 'shared';

    List<String> selectedSplitMembers = List<String>.from(item.splitMembers);

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder:
          (context) => StatefulBuilder(
            builder: (context, setModalState) {
              // 프리미엄 인풋 스타일 데코레이터
              InputDecoration inputDeco(String label, {Widget? prefix}) {
                return InputDecoration(
                  filled: true,
                  fillColor:
                      isDark
                          ? const Color(0xFF1E1E24)
                          : const Color(0xFFF9FAFB),
                  labelText: label,
                  labelStyle: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 1.5,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  prefix: prefix,
                );
              }

              // 세그먼트 버튼 생성 헬퍼
              Widget buildSegmentButton(bool value, String label) {
                final isSelected = isDeposit == value;
                return Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setModalState(() {
                        isDeposit = value;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color:
                            isSelected
                                ? (isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.white)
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
                            fontSize: 12,
                            fontWeight:
                                isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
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

              // 공금/개인 세그먼트 버튼 생성 헬퍼
              Widget buildToggleSegment(bool value, String label) {
                final isSelected = isShared == value;
                return Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setModalState(() {
                        isShared = value;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color:
                            isSelected
                                ? (isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.white)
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
                            fontSize: 12,
                            fontWeight:
                                isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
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

              return Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                  left: 24,
                  right: 24,
                  top: 12,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 상단 드래그 핸들
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '경비 수정',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F5F9),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close,
                                size: 18,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // 슬라이딩 세그먼트 토글
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            buildSegmentButton(false, '지출 기록'),
                            buildSegmentButton(true, '회비 입금'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: titleController,
                        decoration: inputDeco('내역 제목 *'),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: amountController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: inputDeco('금액 *'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 1,
                            child: CustomDropdownFormField<String>(
                              value: selectedCurrency,
                              decoration: inputDeco('통화'),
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
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setModalState(() {
                                    selectedCurrency = val;
                                    if (val ==
                                        widget.workspace.trip.baseCurrency) {
                                      fxRateController.text = "1.0";
                                    }
                                  });
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (selectedCurrency !=
                          widget.workspace.trip.baseCurrency) ...[
                        TextField(
                          controller: fxRateController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: inputDeco(
                            '원화 환산 환율 (1 $selectedCurrency = ? 원)',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      CustomDropdownFormField<String>(
                        value: selectedPayerId,
                        decoration: inputDeco(isDeposit ? '입금자 *' : '결제자 *'),
                        items:
                            widget.workspace.members
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m.id,
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 12,
                                          backgroundColor: AppColors.primary
                                              .withAlpha(20),
                                          backgroundImage:
                                              m.avatarUrl != null &&
                                                      getAvatarUrl(
                                                        m.avatarUrl!,
                                                      ).isNotEmpty
                                                  ? NetworkImage(
                                                    getAvatarUrl(m.avatarUrl!),
                                                  )
                                                  : null,
                                          child:
                                              m.avatarUrl == null ||
                                                      getAvatarUrl(
                                                        m.avatarUrl!,
                                                      ).isEmpty
                                                  ? Text(
                                                    m.name.isNotEmpty
                                                        ? m.name[0]
                                                        : 'U',
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: AppColors.primary,
                                                    ),
                                                  )
                                                  : null,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            m.name,
                                            style: const TextStyle(
                                              fontSize: 13,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() {
                              selectedPayerId = val;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      if (!isDeposit) ...[
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              buildToggleSegment(true, '공금에서 지출'),
                              buildToggleSegment(false, '개인 정산 지출'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          '정산 대상 멤버 선택',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Column(
                          children:
                              widget.workspace.members.map((m) {
                                final isChecked = selectedSplitMembers.contains(
                                  m.id,
                                );
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  decoration: BoxDecoration(
                                    color: isChecked
                                        ? AppColors.primary.withValues(alpha: 0.08)
                                        : (isDark ? const Color(0xFF1E1E24) : Colors.white),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: isChecked
                                          ? AppColors.primary
                                          : (isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200),
                                      width: isChecked ? 1.5 : 1,
                                    ),
                                  ),
                                  child: ListTile(
                                    onTap: () {
                                      setModalState(() {
                                        if (isChecked) {
                                          selectedSplitMembers.remove(m.id);
                                        } else {
                                          selectedSplitMembers.add(m.id);
                                        }
                                      });
                                    },
                                    leading: CircleAvatar(
                                      radius: 18,
                                      backgroundColor: AppColors.primary
                                          .withOpacity(0.1),
                                      backgroundImage:
                                          m.avatarUrl != null &&
                                                  getAvatarUrl(
                                                    m.avatarUrl!,
                                                  ).isNotEmpty
                                              ? NetworkImage(
                                                getAvatarUrl(m.avatarUrl!),
                                              )
                                              : null,
                                      child:
                                          m.avatarUrl == null ||
                                                  getAvatarUrl(
                                                    m.avatarUrl!,
                                                  ).isEmpty
                                              ? Text(
                                                m.name.isNotEmpty
                                                    ? m.name.substring(0, 1)
                                                    : 'M',
                                                style: const TextStyle(
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 12,
                                                ),
                                              )
                                              : null,
                                    ),
                                    title: Text(
                                      m.name,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    trailing: Icon(
                                      isChecked
                                          ? Icons.check_circle
                                          : Icons.radio_button_unchecked,
                                      color: isChecked
                                          ? AppColors.primary
                                          : (isDark ? const Color(0xFF6B6B80) : Colors.grey.shade300),
                                    ),
                                  ),
                                );
                              }).toList(),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: noteController,
                        decoration: inputDeco('메모 / 상세 정보'),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () async {
                          if (titleController.text.trim().isEmpty) return;
                          final amount =
                              double.tryParse(amountController.text) ?? 0.0;
                          if (amount <= 0) return;
                          final fx =
                              double.tryParse(fxRateController.text) ?? 1.0;

                          String updatedNote = noteController.text.trim();
                          if (isDeposit) {
                            try {
                              final parsed =
                                  jsonDecode(item.note) as Map<String, dynamic>;
                              parsed['note'] = updatedNote;
                              updatedNote = jsonEncode(parsed);
                            } catch (_) {
                              updatedNote = jsonEncode({
                                'note':
                                    updatedNote.isEmpty ? '회비 납부' : updatedNote,
                                'payerType': 'shared',
                                'payMethod': 'cash',
                                'isDeposit': true,
                              });
                            }
                          } else {
                            try {
                              final parsed =
                                  jsonDecode(item.note) as Map<String, dynamic>;
                              parsed['memo'] = updatedNote;
                              updatedNote = jsonEncode(parsed);
                            } catch (_) {
                              updatedNote = jsonEncode({
                                'memo': updatedNote,
                                'payerType': isShared ? 'shared' : 'individual',
                                'payMethod': 'cash',
                                'isDeposit': false,
                                'usageType': 'shared',
                              });
                            }
                          }

                          Navigator.pop(context);
                          await _updateExpense(
                            id: item.id,
                            title: titleController.text.trim(),
                            totalAmount: amount,
                            currency: selectedCurrency,
                            fxRate: fx,
                            paidBy: selectedPayerId,
                            payerType:
                                isDeposit
                                    ? 'deposit'
                                    : (isShared ? 'shared' : 'individual'),
                            isDeposit: isDeposit,
                            splitMembers:
                                isDeposit
                                    ? [selectedPayerId]
                                    : selectedSplitMembers,
                            note: updatedNote,
                          );
                        },
                        child: const Text(
                          '수정 완료',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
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

  // Database Handlers
  Future<void> _addExpense({
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required String paidBy,
    required String payerType,
    required bool isDeposit,
    required List<String> splitMembers,
    required String note,
  }) async {
    final client = Supabase.instance.client;
    final amountBase = totalAmount * fxRate;

    try {
      await client.from('expenses').insert({
        'trip_id': widget.workspace.trip.id,
        'title': title,
        'total_amount': totalAmount,
        'currency': currency,
        'fx_rate': fxRate,
        'amount_base': amountBase,
        'paid_by': paidBy,
        'payer_type': payerType,
        'is_deposit': isDeposit,
        'split_members': splitMembers,
        'note': note,
        'split_type': 'equal',
        'pay_method': 'cash',
        'expense_date': DateTime.now().toIso8601String(),
        'created_by': _currentUserId,
      });

      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('경비 추가 실패: $e')));
      }
    }
  }

  Future<void> _updateExpense({
    required String id,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required String paidBy,
    required String payerType,
    required bool isDeposit,
    required List<String> splitMembers,
    required String note,
  }) async {
    final client = Supabase.instance.client;
    final amountBase = totalAmount * fxRate;

    try {
      await client
          .from('expenses')
          .update({
            'title': title,
            'total_amount': totalAmount,
            'currency': currency,
            'fx_rate': fxRate,
            'amount_base': amountBase,
            'paid_by': paidBy,
            'payer_type': payerType,
            'is_deposit': isDeposit,
            'split_members': splitMembers,
            'note': note,
          })
          .eq('id', id);

      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('경비 수정 실패: $e')));
      }
    }
  }

  Future<void> _deleteExpense(String id) async {
    final client = Supabase.instance.client;
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('경비 내역 삭제'),
            content: const Text('이 경비 기록을 삭제하시겠습니까?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('취소'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('삭제'),
              ),
            ],
          ),
    );

    if (confirm == true) {
      try {
        await client.from('expenses').delete().eq('id', id);
        await ref
            .read(
              tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
            )
            .loadWorkspace(widget.workspace.trip.id);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('경비 삭제 실패: $e')));
        }
      }
    }
  }

  Widget _buildTabChip(String tabValue, String label) {
    final isSelected = _activeTab == tabValue;
    return GestureDetector(
      onTap: () {
        setState(() {
          _activeTab = tabValue;
        });
      },
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? AppColors.primary
                  : AppColors.of(context).catBackground,
          borderRadius: BorderRadius.circular(20),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color:
                isSelected ? Colors.white : AppColors.of(context).textSecondary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final expenses = widget.workspace.expenses;
    final baseCurrency = widget.workspace.trip.baseCurrency;

    final balances = summarizeBalances(expenses, widget.workspace.members);
    final transfers = buildSettlementTransfers(balances);

    // 탭 필터링 적용된 경비 목록
    final filteredExpenses =
        expenses.where((exp) {
          if (_activeTab == 'all') return true;
          final status = exp.settlementStatus ?? 'unsplit';
          return status == _activeTab;
        }).toList();

    // 1. 실시간 환율 및 순 정산 수지 계산
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final userBaseCurrency = dashboardState.userBaseCurrency;

    final colors = AppColors.of(context);
    double myReceiveTotal = 0.0;
    double mySendTotal = 0.0;
    final myTransfers = <SettlementTransfer>[];

    for (final t in transfers) {
      if (t.toUserId == _currentUserId) {
        myReceiveTotal += t.amount;
        myTransfers.add(t);
      } else if (t.fromUserId == _currentUserId) {
        mySendTotal += t.amount;
        myTransfers.add(t);
      }
    }

    final myNetBalance = myReceiveTotal - mySendTotal;
    final myProfile = widget.workspace.members.firstWhere(
      (m) => m.id == _currentUserId,
      orElse:
          () => TripMember(
            id: '',
            name: '여행자',
            role: 'viewer',
            status: 'accepted',
          ),
    );

    // 사용자 기준 통화 환산 스트링 구성 (정산 순수지). 환율 없거나 기준통화와 동일하면 생략.
    String krwEquivalentStr = "";
    if (baseCurrency != userBaseCurrency && dashboardState.rates != null) {
      final convertedAmount = CurrencyUtil.convertToBase(
        amount: myNetBalance.abs(),
        fromCurrency: baseCurrency,
        base: userBaseCurrency,
        rates: dashboardState.rates,
      );
      krwEquivalentStr =
          "≈ ${CurrencyUtil.formatAmount(convertedAmount, userBaseCurrency)}";
    }

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D0D0F) : colors.background,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // 1. 상단 제어 바
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '경비 지출 내역',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 1.5 프리미엄 실시간 정산 현황판 카드 (파란색 그라데이션)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.blue.withOpacity(0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${myProfile.name}님의 실시간 정산 현황',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.85),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            '실시간 환율 적용됨',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          myNetBalance > 0
                              ? '받을 금액: ${_currencySymbol(baseCurrency)} ${myNetBalance.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]},')}'
                              : myNetBalance < 0
                              ? '보낼 금액: ${_currencySymbol(baseCurrency)} ${(-myNetBalance).toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]},')}'
                              : '정산할 내역이 없습니다',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (krwEquivalentStr.isNotEmpty &&
                            myNetBalance != 0) ...[
                          const SizedBox(width: 8),
                          Text(
                            krwEquivalentStr,
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.8),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (myTransfers.isNotEmpty) ...[
                      Divider(
                        color: Colors.white.withOpacity(0.15),
                        height: 24,
                      ),
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: myTransfers.length,
                        separatorBuilder:
                            (context, index) => Divider(
                              color: Colors.white.withOpacity(0.08),
                              height: 12,
                            ),
                        itemBuilder: (context, index) {
                          final t = myTransfers[index];
                          final isMeReceiver = t.toUserId == _currentUserId;
                          final otherMemberName = _getMemberName(
                            isMeReceiver ? t.fromUserId : t.toUserId,
                          );

                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isMeReceiver
                                    ? 'From. $otherMemberName (받기)'
                                    : 'To. $otherMemberName (보내기)',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Row(
                                children: [
                                  Text(
                                    CurrencyUtil.formatAmount(t.amount, baseCurrency),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  if (isMeReceiver && !_isViewer) ...[
                                    const SizedBox(width: 10),
                                    TextButton(
                                      onPressed:
                                          () => _sendDepositReminder(
                                            t.fromUserId,
                                            t.amount,
                                            '정산 송금 요청',
                                          ),
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        backgroundColor: Colors.white
                                            .withOpacity(0.18),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.send,
                                            color: Colors.white,
                                            size: 10,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '정산 요청',
                                            style: TextStyle(
                                              color: Colors.white.withOpacity(
                                                0.95,
                                              ),
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                    // 정산 묶어 정산하기 버튼 배치
                    if (!_isViewer &&
                        expenses.any(
                          (e) =>
                              !e.isDeposit &&
                              (e.settlementStatus ?? 'unsplit') == 'unsplit',
                        )) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _settleAllExpenses,
                          icon: const Icon(
                            Icons.receipt_long_outlined,
                            size: 14,
                            color: AppColors.primary,
                          ),
                          label: const Text(
                            '정산 안 된 경비 묶어서 정산하기',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: AppColors.primary,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor:
                                isDark ? const Color(0xFF161619) : Colors.white,
                            foregroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // 2. 정산 탭 필터 칩 바
          SliverToBoxAdapter(
            child: Container(
              height: 48,
              margin: const EdgeInsets.only(bottom: 8),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                children: [
                  _buildTabChip('all', '전체 (${expenses.length})'),
                  _buildTabChip(
                    'unsplit',
                    '미배분 (${expenses.where((e) => !e.isDeposit && (e.settlementStatus ?? 'unsplit') == 'unsplit').length})',
                  ),
                  _buildTabChip(
                    'unsettled',
                    '송금 대기 (${expenses.where((e) => e.settlementStatus == 'unsettled').length})',
                  ),
                  _buildTabChip(
                    'settled',
                    '정산 완료 (${expenses.where((e) => e.settlementStatus == 'settled').length})',
                  ),
                ],
              ),
            ),
          ),

          // 4. 경비 지출 리스트 영역
          filteredExpenses.isEmpty
              ? SliverFillRemaining(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.receipt_long,
                        size: 48,
                        color: Colors.grey,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _activeTab == 'unsplit'
                            ? '정산 전 경비가 없습니다.'
                            : _activeTab == 'unsettled'
                            ? '송금 대기 중인 경비가 없습니다.'
                            : _activeTab == 'settled'
                            ? '정산 완료된 경비가 없습니다.'
                            : '등록된 지출 내역이 없습니다.',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              )
              : SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final expense = filteredExpenses[index];
                    final isDeposit = expense.isDeposit;
                    final isShared = expense.payerType == 'shared';

                    return GestureDetector(
                      onTap:
                          _isViewer
                              ? null
                              : () => _showEditExpenseSheet(expense),
                      child: Card(
                        elevation: 0,
                        color: isDark ? const Color(0xFF161619) : Colors.white,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade100,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              isDeposit
                                                  ? (_isRequestDeposit(
                                                        expense.note,
                                                      )
                                                      ? (_getRequestStatus(
                                                                expense.note,
                                                              ) ==
                                                              'completed'
                                                          ? Colors.green
                                                              .withAlpha(26)
                                                          : _getRequestStatus(
                                                                expense.note,
                                                              ) ==
                                                              'sent'
                                                          ? Colors.blue
                                                              .withAlpha(26)
                                                          : Colors.orange
                                                              .withAlpha(26))
                                                      : Colors.green.withAlpha(
                                                        26,
                                                      ))
                                                  : isShared
                                                  ? Colors.blue.withAlpha(26)
                                                  : Colors.orange.withAlpha(26),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          isDeposit
                                              ? (_isRequestDeposit(expense.note)
                                                  ? (_getRequestStatus(
                                                            expense.note,
                                                          ) ==
                                                          'completed'
                                                      ? '회비 입금 완료'
                                                      : _getRequestStatus(
                                                            expense.note,
                                                          ) ==
                                                          'sent'
                                                      ? '송금 승인 대기'
                                                      : '회비 납부 대기')
                                                  : '회비 입금')
                                              : isShared
                                              ? '공금 결제'
                                              : '개인 결제',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color:
                                                isDeposit
                                                    ? (_isRequestDeposit(
                                                          expense.note,
                                                        )
                                                        ? (_getRequestStatus(
                                                                  expense.note,
                                                                ) ==
                                                                'completed'
                                                            ? Colors.green
                                                            : _getRequestStatus(
                                                                  expense.note,
                                                                ) ==
                                                                'sent'
                                                            ? Colors.blue
                                                            : Colors.orange)
                                                        : Colors.green)
                                                    : isShared
                                                    ? Colors.blue
                                                    : Colors.orange,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        expense.expenseDate.substring(0, 10),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      Text(
                                        CurrencyUtil.formatAmount(
                                          expense.totalAmount,
                                          expense.currency,
                                        ),
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color:
                                              isDeposit
                                                  ? Colors.green
                                                  : colors.textPrimary,
                                        ),
                                      ),
                                      if (!_isViewer) ...[
                                        const SizedBox(width: 8),
                                        GestureDetector(
                                          onTap:
                                              () => _deleteExpense(expense.id),
                                          child: const Icon(
                                            Icons.delete_outline,
                                            color: Colors.grey,
                                            size: 18,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          expense.title,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                        if (_parseNoteDisplay(
                                          expense.note,
                                        ).isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            _parseNoteDisplay(expense.note),
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: colors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  if (expense.currency != userBaseCurrency &&
                                      dashboardState.rates != null)
                                    Text(
                                      '(≈ ${CurrencyUtil.formatAmount(CurrencyUtil.convertToBase(amount: expense.totalAmount, fromCurrency: expense.currency, base: userBaseCurrency, rates: dashboardState.rates), userBaseCurrency)})',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                              const Divider(height: 20, thickness: 0.5),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '결제자: ${_getMemberName(expense.paidBy)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  if (!isDeposit &&
                                      expense.splitMembers.isNotEmpty)
                                    Text(
                                      '대상자: ${expense.splitMembers.map(_getMemberName).join(', ')}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                              if (isDeposit &&
                                  _isRequestDeposit(expense.note)) ...[
                                const SizedBox(height: 12),
                                _buildRequestActionButtons(expense),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  }, childCount: filteredExpenses.length),
                ),
              ),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 12),
          ),
        ],
      ),
      floatingActionButton:
          (!_isViewer)
              ? FloatingActionButton(
                onPressed: () {
                  final isMeTreasurer = _currentUserId == _getTreasurerId();
                  if (isMeTreasurer) {
                    showModalBottomSheet(
                      context: context,
                      builder:
                          (context) => SafeArea(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ListTile(
                                  leading: const Icon(
                                    Icons.add_card_outlined,
                                    color: AppColors.primary,
                                  ),
                                  title: const Text(
                                    '경비 내역 추가',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.pop(context);
                                    GoRouter.of(context).push(
                                      '/trips/${widget.workspace.trip.id}/expense/add',
                                    );
                                  },
                                ),
                                ListTile(
                                  leading: const Icon(
                                    Icons.account_balance_wallet_outlined,
                                    color: Colors.orange,
                                  ),
                                  title: const Text(
                                    '공금 회비 요청 (멤버 대상)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.pop(context);
                                    _showCreateDepositRequestDialog();
                                  },
                                ),
                              ],
                            ),
                          ),
                    );
                  } else {
                    GoRouter.of(
                      context,
                    ).push('/trips/${widget.workspace.trip.id}/expense/add');
                  }
                },
                backgroundColor: colors.primary,
                child: const Icon(Icons.add, color: Colors.white),
              )
              : null,
    );
  }

  Widget _buildRequestActionButtons(Expense expense) {
    final status = _getRequestStatus(expense.note);
    final treasurerId = _getTreasurerId();
    final isMePayer = expense.paidBy == _currentUserId;
    final isMeTreasurer = _currentUserId == treasurerId;

    if (status == 'pending' && isMePayer) {
      return SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: const Icon(Icons.send, size: 14),
          label: const Text(
            '송금 완료 처리',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          onPressed:
              () => _updateDepositStatus(expense.id, expense.note, 'sent'),
        ),
      );
    }

    if (status == 'sent' && isMeTreasurer) {
      return SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: const Icon(Icons.check, size: 14),
          label: const Text(
            '입금 승인 완료',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          onPressed:
              () => _updateDepositStatus(expense.id, expense.note, 'completed'),
        ),
      );
    }

    if (status == 'pending' && isMeTreasurer) {
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.primary),
            padding: const EdgeInsets.symmetric(vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: const Icon(Icons.notifications_active_outlined, size: 14),
          label: const Text(
            '독촉 알림 보내기',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          onPressed:
              () => _sendDepositReminder(
                expense.paidBy,
                expense.totalAmount,
                _parseNoteDisplay(expense.note),
              ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  void _showCreateDepositRequestDialog() {
    final amountController = TextEditingController();
    final noteController = TextEditingController(text: "1차 회비 납부");
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (context) {
        InputDecoration inputDeco(String label) {
          return InputDecoration(
            filled: true,
            fillColor:
                isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
            labelText: label,
            labelStyle: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(
                color: AppColors.primary,
                width: 1.5,
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
          );
        }

        return Dialog(
          backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color:
                            isDark
                                ? Colors.amber.shade900.withAlpha(50)
                                : Colors.amber.shade50,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.monetization_on,
                        color: Colors.amber,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      '공금 회비 요청',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  '자신을 제외한 모든 멤버들에게 회비 납부를 요청합니다.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  style: TextStyle(
                    color: isDark ? Colors.white : AppColors.textPrimary,
                    fontSize: 14,
                  ),
                  decoration: inputDeco(
                    '요청 금액 (${widget.workspace.trip.baseCurrency}) *',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  style: TextStyle(
                    color: isDark ? Colors.white : AppColors.textPrimary,
                    fontSize: 14,
                  ),
                  decoration: inputDeco('메모 (예: 1차 회비) *'),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          side: BorderSide(
                            color:
                                isDark
                                    ? const Color(0xFF2A2A38)
                                    : Colors.grey.shade300,
                          ),
                        ),
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          '취소',
                          style: TextStyle(
                            color:
                                isDark
                                    ? Colors.white70
                                    : AppColors.textSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () {
                          final amount =
                              double.tryParse(amountController.text) ?? 0.0;
                          final note = noteController.text.trim();
                          if (amount <= 0 || note.isEmpty) return;

                          Navigator.pop(context);
                          _createDepositRequest(amount: amount, note: note);
                        },
                        child: const Text(
                          '요청하기',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _createDepositRequest({
    required double amount,
    required String note,
  }) async {
    final client = Supabase.instance.client;
    final tripId = widget.workspace.trip.id;
    final baseCurrency = widget.workspace.trip.baseCurrency;
    final senderId = _currentUserId;
    if (senderId == null) return;

    final targetMembers =
        widget.workspace.members.where((m) => m.id != senderId).toList();
    if (targetMembers.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('요청할 멤버가 없습니다.')));
      }
      return;
    }

    try {
      final senderData =
          await client
              .from('profiles')
              .select('name')
              .eq('id', senderId)
              .maybeSingle();
      final senderName = senderData?['name'] ?? '총무';

      for (final m in targetMembers) {
        final packedMemo = jsonEncode({
          'note': '회비 요청: $note',
          'payerType': 'shared',
          'payMethod': 'cash',
          'isDeposit': true,
          'isRequest': true,
          'requestStatus': 'pending',
        });

        await client.from('expenses').insert({
          'trip_id': tripId,
          'title': '회비 요청: $note',
          'total_amount': amount,
          'currency': baseCurrency,
          'fx_rate': 1.0,
          'amount_base': amount,
          'paid_by': m.id,
          'payer_type': 'shared',
          'is_deposit': true,
          'split_members': [m.id],
          'note': packedMemo,
          'split_type': 'equal',
          'pay_method': 'cash',
          'expense_date': DateTime.now().toIso8601String(),
          'created_by': senderId,
        });

        await client.from('notifications').insert({
          'user_id': m.id,
          'trip_id': tripId,
          'title': '공금 회비 납부 요청 💰',
          'body':
              '$senderName님이 회비 ${amount.toStringAsFixed(0)}원 납부를 요청했습니다: "회비 요청: $note"',
          'type': 'deposit_request',
          'dedupe_key':
              'deposit_request:$tripId:${m.id}:${DateTime.now().millisecondsSinceEpoch}',
        });
      }

      await ref
          .read(tripWorkspaceViewModelProvider(tripId).notifier)
          .loadWorkspace(tripId);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('회비 납부 요청이 완료되었습니다.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('회비 요청 실패: $e')));
      }
    }
  }
}

// getAvatarUrl helper imported from avatar_helper.dart

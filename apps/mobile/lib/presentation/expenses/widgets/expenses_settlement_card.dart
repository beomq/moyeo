import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import '../../../../core/util/settlement_helper.dart';
import '../../../../core/util/currency_util.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';

class ExpensesSettlementCard extends ConsumerWidget {
  final TripWorkspace workspace;
  final VoidCallback onSettleAll;
  final bool currencyComplete;

  const ExpensesSettlementCard({
    super.key,
    required this.workspace,
    required this.onSettleAll,
    required this.currencyComplete,
  });

  String _getMemberName(String userId) {
    final member = workspace.members.where((m) => m.id == userId).firstOrNull;
    return member?.name ?? '알 수 없는 멤버';
  }

  String _currencySymbol(String currency) {
    return currency == "JPY"
        ? "¥"
        : currency == "USD"
        ? "\$"
        : "₩";
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final expenses = workspace.expenses;
    final baseCurrency = workspace.trip.baseCurrency;
    final currentUserId = ref.watch(currentUserProvider)?.id;

    final balances = summarizeBalances(expenses, workspace.members);
    final transfers = buildSettlementTransfers(balances);

    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(workspace.trip.id),
    );
    final userBaseCurrency = dashboardState.userBaseCurrency;

    double myReceiveTotal = 0.0;
    double mySendTotal = 0.0;
    final myTransfers = <SettlementTransfer>[];

    for (final t in transfers) {
      if (t.toUserId == currentUserId) {
        myReceiveTotal += t.amount;
        myTransfers.add(t);
      } else if (t.fromUserId == currentUserId) {
        mySendTotal += t.amount;
        myTransfers.add(t);
      }
    }

    final myNetBalance = myReceiveTotal - mySendTotal;
    final myProfile = workspace.members.firstWhere(
      (m) => m.id == currentUserId,
      orElse:
          () => TripMember(
            id: '',
            name: '여행자',
            role: 'viewer',
            status: 'accepted',
          ),
    );

    final memberAccess = resolveTripMemberAccess(workspace, currentUserId);
    final isViewer = memberAccess.isViewer;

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

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors:
              isDark
                  ? const [Color(0xFF1E3A8A), Color(0xFF172554)]
                  : const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: AppDecorations.borderXLarge,
        boxShadow: [
          BoxShadow(
            color:
                isDark
                    ? Colors.black.withValues(alpha: 0.4)
                    : Colors.blue.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: AppSpacing.all20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                currencyComplete
                    ? '${myProfile.name}님의 확정 정산 현황'
                    : '${myProfile.name}님의 정산 합계 확인 필요',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  currencyComplete ? '통화 원장 확인됨' : '합계 비활성화',
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          if (currencyComplete) ...[
            Gaps.h10,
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
                  style: AppTextStyles.titleLarge.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                if (krwEquivalentStr.isNotEmpty && myNetBalance != 0) ...[
                  Gaps.w8,
                  Text(
                    krwEquivalentStr,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (currencyComplete && myTransfers.isNotEmpty) ...[
            Divider(color: Colors.white.withValues(alpha: 0.15), height: 24),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: myTransfers.length,
              separatorBuilder:
                  (context, index) => Divider(
                    color: Colors.white.withValues(alpha: 0.08),
                    height: 12,
                  ),
              itemBuilder: (context, index) {
                final t = myTransfers[index];
                final isMeReceiver = t.toUserId == currentUserId;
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
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      CurrencyUtil.formatAmount(t.amount, baseCurrency),
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
          if (!currencyComplete) ...[
            Gaps.h16,
            Text(
              '환율 초안, 이전 기록 또는 분담 누락을 먼저 확인해야 정산 완료 처리할 수 있습니다.',
              style: AppTextStyles.caption.copyWith(
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ],
          if (currencyComplete &&
              !isViewer &&
              expenses.any(
                (e) =>
                    isExpenseSettleable(e) &&
                    (e.settlementStatus ?? 'unsplit') != 'settled',
              )) ...[
            Gaps.h16,
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: onSettleAll,
                icon: Icon(
                  Icons.receipt_long_outlined,
                  size: 14,
                  color: AppColors.of(context).primary,
                ),
                label: Text(
                  '정산 완료 처리',
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColors.of(context).primary,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.of(context).surface,
                  foregroundColor: AppColors.of(context).primary,
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.s10),
                  shape: RoundedRectangleBorder(
                    borderRadius: AppDecorations.borderMedium,
                  ),
                  elevation: 0,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

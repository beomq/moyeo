import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import '../../../../core/util/avatar_helper.dart';
import '../../../../core/util/currency_util.dart';
import '../../../../core/util/settlement_helper.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';

class ExpenseItemCard extends StatelessWidget {
  final Expense expense;
  final TripWorkspace workspace;
  final String userBaseCurrency;
  final Map<String, double>? rates;

  const ExpenseItemCard({
    super.key,
    required this.expense,
    required this.workspace,
    required this.userBaseCurrency,
    required this.rates,
  });

  String _getMemberName(String userId) {
    final member = workspace.members.where((m) => m.id == userId).firstOrNull;
    return member?.name ?? '알 수 없는 멤버';
  }

  String _paymentTypeLabel(Expense exp) {
    if (exp.paymentType == 'common') return '공금';
    if (exp.paymentType == 'private') return '나만 보기';
    return '개인돈 정산';
  }

  Widget _buildMemberAvatar(
    BuildContext context,
    TripMember member, {
    double radius = 14,
  }) {
    final url = member.avatarUrl != null ? getAvatarUrl(member.avatarUrl!) : '';
    final fallback = member.name.isNotEmpty ? member.name.substring(0, 1) : 'M';
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.of(context).primary.withAlpha(30),
      backgroundImage: url.isNotEmpty ? NetworkImage(url) : null,
      child:
          url.isEmpty
              ? Text(
                fallback,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontSize: radius * 0.65,
                  fontWeight: FontWeight.bold,
                  color: AppColors.of(context).primary,
                ),
              )
              : null,
    );
  }

  void _showSplitEditor(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppDecorations.radiusXLarge),
        ),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s20,
                  AppSpacing.s12,
                  AppSpacing.s20,
                  AppSpacing.s20,
                ),
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              margin: const EdgeInsets.only(
                                bottom: AppSpacing.s16,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade300,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '정산 세부 세팅',
                                style: AppTextStyles.titleMedium.copyWith(
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.of(context).textPrimary,
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.close,
                                  color: AppColors.of(context).textSecondary,
                                ),
                                onPressed: () => Navigator.pop(context),
                              ),
                            ],
                          ),
                          Gaps.h16,
                          ExpenseSplitEditor(
                            expense: expense,
                            workspace: workspace,
                            onSaved: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final status = expense.settlementStatus ?? 'unsplit';

    final splitResult = calculateExpenseSplits(
      expense: expense,
      members: workspace.members,
    );
    final splitMemberIds = splitResult.splits.keys.toList();

    return GestureDetector(
      onTap: () {
        context.push('/trips/${workspace.trip.id}/expense/${expense.id}');
      },
      child: Card(
        elevation: 0,
        color: AppColors.of(context).surface,
        margin: const EdgeInsets.only(bottom: AppSpacing.s12),
        shape: RoundedRectangleBorder(
          borderRadius: AppDecorations.borderLarge,
          side: BorderSide(
            color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
          ),
        ),
        child: Padding(
          padding: AppSpacing.all16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 제목 + 뱃지 | 원래 통화 금액
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                expense.title,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Gaps.w6,
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.s6,
                                vertical: AppSpacing.s2,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    status == 'settled'
                                        ? Colors.green.withAlpha(26)
                                        : Colors.orange.withAlpha(26),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                status == 'settled' ? '정산 완료' : '정산 전',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color:
                                      status == 'settled'
                                          ? Colors.green
                                          : Colors.orange,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Gaps.h4,
                        Text(
                          '${expense.expenseDate.substring(0, 10)} · ${_getMemberName(expense.paidBy)} · ${_paymentTypeLabel(expense)}',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            color: colors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Gaps.w12,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        CurrencyUtil.formatAmount(
                          expense.totalAmount,
                          expense.currency,
                        ),
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: colors.textPrimary,
                        ),
                      ),
                      if (expense.currency != userBaseCurrency && rates != null)
                        Text(
                          '≈ ${CurrencyUtil.formatAmount(CurrencyUtil.convertToBase(amount: expense.totalAmount, fromCurrency: expense.currency, base: userBaseCurrency, rates: rates), userBaseCurrency)}',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              // 참여 멤버 아바타 + 설정 아이콘
              if (expense.paymentType == 'personal') ...[
                Gaps.h10,
                const Divider(height: 1),
                Gaps.h10,
                Row(
                  children: [
                    SizedBox(
                      width:
                          splitMemberIds.isEmpty
                              ? 0
                              : 24 + (splitMemberIds.length - 1) * 16,
                      height: 24,
                      child: Stack(
                        children: [
                          for (var i = 0; i < splitMemberIds.length; i++) ...[
                            Positioned(
                              left: i * 16,
                              child: Builder(
                                builder: (context) {
                                  final member =
                                      workspace.members
                                          .where(
                                            (m) => m.id == splitMemberIds[i],
                                          )
                                          .firstOrNull;
                                  if (member == null) {
                                    return const SizedBox.shrink();
                                  }
                                  return _buildMemberAvatar(
                                    context,
                                    member,
                                    radius: 12,
                                  );
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (status != 'settled')
                      IconButton(
                        onPressed: () => _showSplitEditor(context),
                        icon: Icon(
                          Icons.edit_note,
                          size: 20,
                          color: AppColors.of(context).primary,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

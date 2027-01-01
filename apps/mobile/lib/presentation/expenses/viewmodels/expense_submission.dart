import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/global_currency_requests.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_expense_plan.dart';
import 'expense_form_state.dart';
import 'expense_memo.dart';

ExpenseCommand expenseSubmission({
  required ExpenseAccess access,
  required ExpenseFormKey key,
  required ExpenseFormState form,
  required String title,
  required String amount,
  required String rate,
  required String note,
  ExpenseDecimals? decimals,
  bool review = false,
}) {
  final row = access.read.byExpenseId[key.expenseId];
  final old = row?.expense;
  if (!form.isInitialized ||
      form.expenseDate == null ||
      (key.expenseId != null &&
          (old == null || !identical(old, form.editingExpense)))) {
    throw ExpenseWriteError.stale;
  }
  final base = access.read.snapshot.baseCurrency;
  final private = form.visibility == ExpenseVisibility.private;
  if (private &&
      (form.usage != ExpenseUsage.private || form.splitMemberIds.isNotEmpty)) {
    throw const FormatException('나만 보기는 개인 지출 (정산 제외)에서만 사용할 수 있어요.');
  }
  if (old != null &&
      old.paymentType == 'private' &&
      form.usage == ExpenseUsage.shared) {
    throw const FormatException('기존 개인 지출은 공동 지출로 전환할 수 없어요.');
  }
  if (base != form.currency &&
      rate.trim().isNotEmpty &&
      !RegExp(r'^\d{1,18}(\.\d{1,12})?$').hasMatch(rate.trim())) {
    throw const FormatException('올바른 환율을 입력해 주세요.');
  }
  final ledger = row?.ledger;
  final legacy =
      old != null &&
      old.visibility == ExpenseVisibility.trip &&
      (ledger == null || ledger.fx.kind == FxKind.legacyUnknown);
  final ids =
      private || (legacy && form.splitMemberIds.isEmpty)
          ? [access.viewer.userId]
          : form.splitMemberIds;
  if (ids.toSet().length != ids.length ||
      !ids.every(access.members.containsKey)) {
    throw const FormatException('현재 여행 멤버를 다시 선택해 주세요.');
  }
  final plan = GlobalCurrencyExpensePlan.build(
    catalog: access.read.catalog.values.toList(),
    title: title,
    amountText: amount,
    originalCurrency: form.currency,
    baseCurrency: base,
    rateText: rate,
    paidBy: private ? access.viewer.userId : form.paidBy ?? '',
    participantIds: ids,
  );
  final max = BigInt.parse('9223372036854775807');
  if (plan.originalAmountMinor > max ||
      (plan.baseAmountMinor ?? BigInt.zero) > max) {
    throw const FormatException('저장 가능한 금액을 초과했어요.');
  }
  if (plan.isDraft && (private || old != null)) {
    throw const FormatException('이 경비에는 양수 환율이 필요해요.');
  }
  final memo = buildExpenseMemo(usage: form.usage, note: note);
  final usage = form.usage == ExpenseUsage.shared ? 'shared' : 'individual';
  final memoPatch = {
    if (old != null && note != expenseNote(old)) 'memo': note,
    if (old != null && form.usage.paymentType != old.paymentType) ...{
      'paymentType': form.usage.paymentType,
      'usageType': form.usage.databaseUsageType,
      'payerType': form.usage == ExpenseUsage.common ? 'shared' : 'individual',
    },
  };
  if (private && (old == null || old.visibility == ExpenseVisibility.private)) {
    return ExpenseCommand(ExpenseOperation.personal, key.tripId, {
      ...access.versions,
      'p_title': plan.title,
      'p_original_amount_minor': '${plan.originalAmountMinor}',
      'p_original_currency': form.currency,
      'p_fx_to_base': plan.fx!.rate,
      'p_expense_date': form.expenseDate,
      'p_schedule_id': old?.scheduleId ?? key.scheduleId,
      'p_expense_id': old?.id,
      'p_memo': old == null ? jsonDecode(memo) : memoPatch,
    });
  }
  if (old == null) {
    final params = {
      'p_trip_id': key.tripId,
      'p_schedule_id': key.scheduleId,
      'p_place_id': null,
      'p_title': plan.title,
      'p_paid_by': plan.paidBy,
      'p_expense_date': form.expenseDate,
      'p_memo': memo,
      'p_usage_type': usage,
      'p_participant_ids': plan.participantIds,
      'p_original_amount_minor': '${plan.originalAmountMinor}',
      'p_original_currency': form.currency,
    };
    if (plan.isDraft) {
      return ExpenseCommand(ExpenseOperation.draft, key.tripId, params);
    }
    return ExpenseCommand(ExpenseOperation.create, key.tripId, {
      ...params,
      'p_base_amount_minor': '${plan.baseAmountMinor}',
      'p_fx_kind': plan.fx!.kind.wireName,
      'p_fx_to_base': plan.fx!.rate,
      'p_provider': null,
      'p_quoted_at': null,
      'p_rate_date': null,
      'p_fetched_at': null,
      'p_participant_amounts_minor': [
        for (final n in plan.participantAmountsMinor) '$n',
      ],
    });
  }
  if (form.paidBy != old.paidBy) {
    throw const FormatException('기존 결제자는 변경할 수 없어요.');
  }
  final edits = {
    if (plan.title != old.title) 'title': plan.title,
    if (form.expenseDate != old.expenseDate.substring(0, 10))
      'expense_date': form.expenseDate,
    if (form.visibility != old.visibility) 'visibility': form.visibility.name,
    if (form.usage.paymentType != old.paymentType ||
        form.visibility != old.visibility)
      'usage_type': usage,
    if (memoPatch.isNotEmpty) 'memo': memoPatch,
  };
  final priorRate = ledger?.fx.rate ?? decimals?.rate;
  final priorAmount =
      ledger?.originalAmountMinor ??
      MoneyMinor.parse(
        decimals!.amount,
        exponent: access.read.catalog[old.currency]!.exponent,
      );
  final sameRate =
      form.currency == old.currency &&
      (base == form.currency || _equalRates(priorRate!, plan.fx!.rate));
  final amountsChanged = plan.originalAmountMinor != priorAmount || !sameRate;
  final participantsChanged =
      !private &&
      !setEquals(form.splitMemberIds.toSet(), old.splitMembers.toSet());
  if (edits.isNotEmpty) {
    if (amountsChanged || participantsChanged || review) {
      throw const FormatException('기본 정보와 금액·분담 변경은 각각 저장해 주세요.');
    }
    return access.change(old.id, 'edit', edits);
  }
  if (legacy && !review) {
    throw const FormatException('이전 기록은 경비 기록을 먼저 확인해 주세요.');
  }
  if (!legacy && !amountsChanged && !participantsChanged) {
    throw const FormatException('변경된 내용이 없어요.');
  }
  final priorShares =
      legacy
          ? decimals!.shares
          : {
            for (final s in row!.shares)
              s.userId: s.amountMinor ?? (throw ExpenseWriteError.denied),
          };
  if (legacy &&
      (priorAmount != plan.originalAmountMinor ||
          old.currency != form.currency ||
          decimals!.base != plan.baseAmountMinor ||
          priorShares.isEmpty ||
          participantsChanged)) {
    throw const FormatException('원금·기준 금액·참여자가 기존 내역과 일치해야 해요.');
  }
  final keepShares =
      !participantsChanged &&
      (legacy || plan.baseAmountMinor == ledger!.baseAmountMinor);
  final values =
      keepShares
          ? [
            for (final id in plan.participantIds)
              priorShares[id] ?? (throw ExpenseWriteError.denied),
          ]
          : plan.participantAmountsMinor;
  if (values.fold(BigInt.zero, (a, b) => a + b) != plan.baseAmountMinor) {
    throw const FormatException('분담 합계가 기준 금액과 달라요.');
  }
  final data =
      ExpenseV2Update(
        expenseId: old.id,
        originalAmountMinor: plan.originalAmountMinor,
        originalCurrency: form.currency,
        baseAmountMinor: plan.baseAmountMinor!,
        fx: sameRate && !legacy ? ledger!.fx : plan.fx!,
        participantIds: plan.participantIds,
        participantAmountsMinor: values,
      ).toAmountChange();
  if (legacy) return access.review(old.id, 'ledger', data);
  if (!amountsChanged) {
    return access.change(old.id, 'split', {'shares': data['shares']});
  }
  return access.change(old.id, 'amounts', data);
}

bool _equalRates(String first, String second) {
  final a = DecimalRate.parse(first);
  final b = DecimalRate.parse(second);
  return a.numerator * b.denominator == b.numerator * a.denominator;
}

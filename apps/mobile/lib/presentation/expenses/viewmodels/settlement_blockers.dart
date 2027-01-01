import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';

/// 정산을 막는 경비를 풀려고 여는 곳.
enum BlockerStep {
  /// 지출 수정의 '나눈 금액 그대로 확정'.
  confirmRecord,

  /// 지출 상세의 '기존 마감 유지'와 '미수납으로 다시 열기'.
  reviewClosure,

  /// 환율 정하기 창.
  setRate,

  /// 지우고 새로 적을 수 있는 지출 상세.
  rewrite,
}

/// 정산을 막는 경비 하나. [step]은 지금 보는 사람이 직접 할 수 있을 때만 있다.
/// 서버가 거절할 버튼은 누구에게도 주지 않는다.
typedef SettlementBlocker =
    ({
      String title,
      String why,
      bool stuck,
      BlockerStep? step,
      Expense? expense,
      ExpenseCurrencyDraft? draft,
    });

/// 정산을 막는 경비를, 내가 할 수 있는 것부터 아무도 할 수 없는 것까지 늘어놓는다.
///
/// 이전 기록은 적은 사람만, 예전 마감은 결제자만, 환율은 적은 사람만 정한다.
/// [drafts]는 내가 적은 것만 온다. 남의 것은 서버가 있다는 것만 알려 준다.
List<SettlementBlocker> settlementBlockers(
  ExpenseAccess access, {
  required List<ExpenseCurrencyDraft>? drafts,
  required String Function(String id) name,
}) {
  final me = access.viewer.userId;
  final start = access.read.snapshot.start;
  final found = <SettlementBlocker>[
    for (final row in access.read.rows)
      if (row.expense.visibility == ExpenseVisibility.trip &&
          (access.read.questions(row).isNotEmpty ||
              start == null && _unconfirmed(row)))
        _row(access, row, me, name),
    for (final draft in drafts ?? const <ExpenseCurrencyDraft>[])
      // 떠난 사람을 빼고 정산할 줄 아는 서버는 그 사람이 든 초안을 기다리지 않는다.
      if (start == null || _everyoneIn(access, draft)) _draft(access, draft),
    if (start != null)
      for (final MapEntry(key: user, value: (expenses: _, drafts: count))
          in start.waitingFor.entries)
        if (count > 0 && (user != me || drafts == null || drafts.isEmpty))
          (
            title: '환율을 정하지 않은 경비 $count건',
            why:
                user == me
                    ? '경비 탭에서 환율을 정해 주세요.'
                    : '적은 사람인 ${name(user)}님이 경비 탭에서 환율을 정해야 해요. 무엇인지는 적은 사람에게만 보여요.',
            stuck: false,
            step: null,
            expense: null,
            draft: null,
          ),
    if (start == null &&
        access.read.snapshot.reasons.contains('draft') &&
        (drafts == null || drafts.isEmpty))
      (
        title: '환율을 정하지 않은 경비',
        why:
            '적은 사람에게만 보이는 경비예요. 그 사람이 경비 탭에서 환율을 정해야 해요. '
            '여행을 떠났다면 이 여행은 아직 정산할 수 없어요.',
        stuck: false,
        step: null,
        expense: null,
        draft: null,
      ),
  ];
  int order(SettlementBlocker b) =>
      b.step != null
          ? 0
          : b.stuck
          ? 2
          : 1;
  return [
    for (final n in [0, 1, 2]) ...found.where((b) => order(b) == n),
  ];
}

bool _unconfirmed(SettlementExpenseRow row) =>
    row.ledger == null || row.ledger!.fx.kind == FxKind.legacyUnknown;

SettlementBlocker _row(
  ExpenseAccess access,
  SettlementExpenseRow row,
  String me,
  String Function(String id) name,
) {
  final e = row.expense;
  final here = access.members.containsKey;
  SettlementBlocker say(String why, {BlockerStep? step, bool stuck = false}) =>
      (
        title: e.title,
        why: why,
        stuck: stuck,
        step: step,
        expense: e,
        draft: null,
      );
  const left = '그 사람이 다시 들어오기 전에는 이 여행을 정산할 수 없어요.';
  final everyone = here(e.paidBy) && row.participants.keys.every(here);
  // `start`가 없는 답에서는 계정을 지운 사람이 든 경비도 똑같이 맞지 않는 것으로만
  // 나온다. 그런 경비는 서버가 지우지 않으므로 지우면 된다고 약속하지 않는다.
  final sure = access.read.snapshot.start != null;
  const maybeErased = '계정을 지운 멤버가 있던 경비면 지울 수 없고, 이 여행은 아직 정산할 수 없어요.';

  if (row.reasons.contains('account_erased')) {
    return say('계정을 지운 멤버가 있어 이 여행은 정산할 수 없어요.', stuck: true);
  }
  if (_unconfirmed(row)) {
    if (!here(e.createdBy)) {
      return say('금액을 확인할 수 있는 사람은 적은 사람뿐인데 여행을 떠났어요. $left', stuck: true);
    }
    if (!everyone) {
      return say('결제자나 나눈 사람이 여행을 떠나 금액을 확인할 수 없어요. $left', stuck: true);
    }
    if (!const {
      'owner',
      'editor',
    }.contains(access.members[e.createdBy]!.role)) {
      return say(
        '${name(e.createdBy)}님이 확인해야 하는데 지금은 게스트예요. 여행장이 메이트로 바꾸면 확인할 수 있어요.',
      );
    }
    if (!_exact(access, row)) {
      // 끝났다고 표시한 것은 지울 수도 없다.
      if (row.reasons.any((reason) => reason != 'legacy') ||
          !const {'unsplit', 'unsettled'}.contains(e.settlementStatus)) {
        return say('나눈 금액이 딱 떨어지지 않아 확인할 수 없어요. 이 여행은 정산할 수 없어요.', stuck: true);
      }
      final mine = e.createdBy == me && access.canEdit(row);
      final who = mine ? '' : '${name(e.createdBy)}님이 ';
      return say(
        '나눈 금액이 딱 떨어지지 않아 그대로 확인할 수 없어요. '
        '${sure ? '$who지우고 새로 적으면 정산할 수 있어요.' : '$who지우고 새로 적어야 해요. $maybeErased'}',
        step: mine ? BlockerStep.rewrite : null,
      );
    }
    return access.canReviewLedger(row)
        ? say('예전에 적은 경비라 금액을 한 번 확인해야 해요.', step: BlockerStep.confirmRecord)
        : say('예전에 적은 경비예요. 적은 사람인 ${name(e.createdBy)}님이 금액을 확인해야 해요.');
  }
  final unfit = access.read.questions(row);
  if (unfit.isNotEmpty && unfit.every(ExpenseAccess.unfitReasons.contains)) {
    if (!here(e.createdBy)) {
      return say(
        '금액과 나눈 돈이 서로 맞지 않는데, 지울 수 있는 적은 사람이 여행을 떠났어요. $left',
        stuck: true,
      );
    }
    if (!everyone) {
      return say(
        '금액과 나눈 돈이 서로 맞지 않는데, 결제자나 나눈 사람이 여행을 떠나 지울 수 없어요. $left',
        stuck: true,
      );
    }
    if (const {'unsplit', 'unsettled'}.contains(e.settlementStatus)) {
      final mine = access.canDelete(row);
      return say(
        [
          '금액과 나눈 돈이 서로 맞지 않아요.',
          if (mine)
            sure ? '지우고 새로 적으면 정산할 수 있어요.' : '지우고 새로 적어야 해요.'
          else if (e.createdBy == me)
            '여행장이 메이트로 바꿔 주면 지우고 새로 적을 수 있어요.'
          else
            '적은 사람인 ${name(e.createdBy)}님이 지우고 새로 적어야 해요.',
          if (!sure) maybeErased,
        ].join(' '),
        step: mine ? BlockerStep.rewrite : null,
      );
    }
  }
  if (row.reasons.length == 1 && row.reasons.single == 'ambiguous_status') {
    if (!here(e.paidBy)) {
      return say('돈을 받았는지 확인할 수 있는 사람은 결제자뿐인데 여행을 떠났어요. $left', stuck: true);
    }
    if (!everyone) {
      return say('나눈 사람이 여행을 떠나 돈을 받았는지 확인할 수 없어요. $left', stuck: true);
    }
    if (row.settlementKind == SettlementKind.review) {
      return access.canReviewClosure(row)
          ? say(
            '예전에 정산이 끝났다고 표시한 경비예요. 돈을 받았는지 확인해야 해요.',
            step: BlockerStep.reviewClosure,
          )
          : say(
            '예전에 정산이 끝났다고 표시한 경비예요. 결제자인 ${name(e.paidBy)}님이 돈을 받았는지 확인해야 해요.',
          );
    }
  }
  if (row.reasons.contains('departed')) {
    return say('갚지 않은 돈이 남은 채 결제자나 나눈 사람이 여행을 떠났어요. $left', stuck: true);
  }
  return say('금액과 나눈 돈이 서로 맞지 않아 앱에서 확인할 수 없어요.', stuck: true);
}

bool _everyoneIn(ExpenseAccess access, ExpenseCurrencyDraft draft) =>
    [draft.paidBy, ...draft.participantIds].every(access.members.containsKey);

SettlementBlocker _draft(ExpenseAccess access, ExpenseCurrencyDraft draft) {
  final everyone = _everyoneIn(access, draft);
  final (why, step) = switch ((everyone, access.editor)) {
    (false, _) => (
      '결제자나 나눌 사람이 여행을 떠나 환율을 정할 수 없어요. 그 사람이 다시 들어오기 전에는 이 여행을 정산할 수 없어요.',
      null,
    ),
    (_, false) => ('지금은 게스트라 환율을 정할 수 없어요. 여행장이 메이트로 바꾸면 정할 수 있어요.', null),
    _ => ('환율을 정해야 정산에 들어가요.', BlockerStep.setRate),
  };
  return (
    title: draft.title,
    why: why,
    stuck: !everyone,
    step: step,
    expense: null,
    draft: draft,
  );
}

/// 서버는 적힌 금액이 그 통화의 가장 작은 단위로 딱 떨어지고, 나눈 돈의 합이 전체와
/// 같을 때만 확인을 받는다. 셋이 나눈 333.3333원은 받지 않는다.
bool _exact(ExpenseAccess access, SettlementExpenseRow row) {
  final original = access.read.catalog[row.expense.currency];
  final base = access.read.snapshot.exponent;
  if (original == null || !original.active || base == null) return false;
  if (row.participants.isEmpty ||
      _minor(row.expense.totalAmount, original.exponent) == null) {
    return false;
  }
  var sum = BigInt.zero;
  for (final share in row.participants.values) {
    final minor = _minor(share.amount, base);
    if (minor == null) return false;
    sum += minor;
  }
  return sum == _minor(row.expense.amountBase, base);
}

BigInt? _minor(num value, int exponent) {
  final parts = value.toString().split('.');
  final fraction =
      parts.length == 1 ? '' : parts[1].replaceFirst(RegExp(r'0+$'), '');
  if (fraction.length > exponent) return null;
  return BigInt.tryParse('${parts[0]}${fraction.padRight(exponent, '0')}');
}

import 'package:moyeo/data/models/trip_models.dart';

/// A shared expense somebody has not paid back yet. A departure of its payer or
/// of one of those [debtors] stops the settlement of the whole trip, the same
/// records the server answers 'departed' for.
typedef OpenShare = ({Expense expense, List<String> debtors});

List<OpenShare> openShares(Iterable<Expense> expenses) => [
  for (final expense in expenses)
    if (expense.visibility == ExpenseVisibility.trip &&
        expense.paymentType == 'personal' &&
        !expense.isDeposit &&
        expense.settlementStatus != 'settled')
      if ([
            for (final share in expense.splits.entries)
              if (share.value > 0 &&
                  share.key != expense.paidBy &&
                  expense.settledSplits[share.key] != true)
                share.key,
          ]
          case final debtors when debtors.isNotEmpty)
        (expense: expense, debtors: debtors),
];

/// "'점심 식사' 외 2건": the first by name, the rest by count.
String openShareNames(List<OpenShare> shares) =>
    "'${shares.first.expense.title}'"
    "${shares.length > 1 ? ' 외 ${shares.length - 1}건' : ''}";

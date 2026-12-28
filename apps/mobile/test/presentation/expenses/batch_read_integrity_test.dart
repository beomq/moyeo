import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/presentation/expenses/viewmodels/settlement_batch_viewmodel.dart';

import '../../core/util/settlement_wire_test.dart' show Json, id;
import 'expense_mutation_fixture.dart';
import 'settlement_batch_fixture.dart';
import 'settlement_batch_flow_test.dart' show mount, tap;

class _Inconsistent extends BatchFixture {
  _Inconsistent(this.source) : super(user: payer, stage: 'open');
  final bool source;

  @override
  Json get batch => {
    ...super.batch,
    if (source) 'expense_ids': [id(999)],
  };

  @override
  Json get transfer => {...super.transfer, if (!source) 'amount_minor': '1'};
}

void main() {
  for (final source in [true, false]) {
    final fault = source ? 'unknown source' : 'wrong frozen amount';
    test('$fault denies the actual receiver before submitting', () async {
      final h = _Inconsistent(source);
      await h.open();
      final access = h.access;
      final b = access.read.snapshot.batch!;
      final p = access.read.projection!;
      expect(access.read.complete, isTrue);
      expect(b.transfers.single.canConfirm, isTrue);
      final provider = settlementBatchProvider(journey);
      h.box.listen(provider, (_, __) {});
      await h.box.read(provider.notifier).submit(access, (
        operation: BatchOperation.confirm,
        preview: null,
        batch: b,
        transfer: b.transfers.single,
        reason: null,
      ));
      expect((h.writes.length, h.applied.length), (0, 0));
      expect(h.box.read(provider).error, ExpenseWriteError.denied);
      expect(p.status, SettlementProjectionStatus.review);
      expect(p.reasons, contains('batch_source_mismatch'));
      expect(p.transfers, isNull);
      expect(p.balances, isEmpty);
      expect(access.read.current, isTrue);
      expect(access.read.rows.single.expense.id, mealId);
    });

    testWidgets('$fault hides the payment instruction and offers reload', (
      tester,
    ) async {
      final h = (await tester.runAsync(() async => _Inconsistent(source)))!;
      await h.open();
      await mount(tester, h, 402);
      await tap(tester, '묶음 열기');
      expect(find.textContaining('아직 받은 기록이 없어요'), findsNothing);
      expect(find.textContaining('→'), findsNothing);
      expect(find.text('돈을 받았어요'), findsNothing);
      expect(find.text('정산 내역 다시 불러오기'), findsOneWidget);
      expect(h.writes, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}

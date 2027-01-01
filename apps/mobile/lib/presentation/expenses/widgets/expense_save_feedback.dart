import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import '../viewmodels/expense_form_state.dart';
import '../viewmodels/expense_form_viewmodel.dart';
import '../viewmodels/expenses_viewmodel.dart';

Future<void> ensureExpenseData(WidgetRef ref, String tripId) async {
  final context = ref.context;
  final viewer = ref.read(currentWorkspaceViewerProvider);
  if (viewer == null) return;
  final workspace = ref.read(currentUserTripWorkspaceProvider(tripId).notifier);
  await workspace.ensureSections(expenseSection);
  if (!context.mounted || ref.read(currentWorkspaceViewerProvider) != viewer) {
    return;
  }
  final read = ref.read(settlementProvider(tripId)).asData?.value;
  if (read != null && read.current && !read.complete) {
    await ref.read(settlementProvider(tripId).notifier).loadAll();
  }
}

Future<void> submitExpenseForm(
  WidgetRef ref,
  ExpenseFormKey key,
  ExpenseAccess access, {
  required String title,
  required String amount,
  required String rate,
  required String note,
  FxSnapshot? reference,
  ExpenseDecimals? decimals,
  bool review = false,
}) async {
  final context = ref.context;
  final controller = ref.read(expenseFormViewModelProvider(key).notifier);
  bool active() =>
      context.mounted &&
      access.viewer == ref.read(currentWorkspaceViewerProvider) &&
      ModalRoute.of(context)?.isCurrent != false;
  if (!context.mounted || !active()) return;
  try {
    final result = await controller.submit(
      access: access,
      title: title,
      amount: amount,
      rate: FxQuote.toPerUnit(
        rate.trim(),
        ref.read(expenseFormViewModelProvider(key)).currency,
        access.read.snapshot.baseCurrency,
      ),
      note: note,
      reference: reference,
      decimals: decimals,
      review: review,
    );
    if (!context.mounted || result == null || !active()) return;
    final message = switch (result) {
      ExpenseSave.draft => '환율을 정하지 않고 저장했어요.',
      ExpenseSave.confirmed => review ? '이전 기록을 확정했어요.' : '경비를 확정했어요.',
      // 본문의 복구 버튼과 여행의 재조회 안내가 이미 실패 상태를 표시한다.
      ExpenseSave.savedButRefreshFailed => null,
    };
    if (message == null) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    Navigator.of(context).pop();
  } on Exception catch (error) {
    if (!context.mounted || !active()) return;
    final message = switch (error) {
      ExpenseWriteError() => error.message,
      FormatException() when !RegExp('[A-Za-z]').hasMatch(error.message) =>
        error.message,
      FormatException() => '통화의 소수 자릿수와 양수 환율을 확인해 주세요.',
      _ => ExpenseWriteError.unknown.message,
    };
    controller.showValidation(message);
  }
}

class ExpenseReadRecovery extends ConsumerWidget {
  const ExpenseReadRecovery(
    this.tripId, {
    super.key,
    this.saved = false,
    this.close = false,
  });
  final String tripId;
  final bool saved;
  final bool close;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    final readStatus = workspaceReadStatusProvider(tripId);
    final status = ref.watch(readStatus);
    if (close) {
      // 본문 대신 공통 안내에서 다시 조회해도 저장된 입력창을 닫는다.
      ref.listen(readStatus, (previous, next) {
        if (previous?.blocking.isNotEmpty == true &&
            next.blocking.isEmpty &&
            next.loaded.containsAll(expenseSection) &&
            viewer != null &&
            viewer == ref.read(currentWorkspaceViewerProvider) &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
    }
    final committed = saved || status.savedButRefreshFailed;
    final data = ref.watch(settlementProvider(tripId));
    if (!committed && data.isLoading && viewer != null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: TextButton.icon(
        icon: const Icon(Icons.refresh),
        label: Text(committed ? '저장 완료 · 새로고침' : '경비를 불러오지 못했어요. 다시 시도'),
        onPressed: () async {
          final vm = ref.read(
            currentUserTripWorkspaceProvider(tripId).notifier,
          );
          if (status.blocking.isNotEmpty) {
            await vm.retryFailedReads();
            return;
          }
          final result = await vm.refreshSections(expenseSection);
          if (!context.mounted ||
              viewer != ref.read(currentWorkspaceViewerProvider)) {
            return;
          }
          if (close &&
              result.when(success: (_) => true, failure: (_) => false) &&
              ModalRoute.of(context)?.isCurrent != false) {
            Navigator.of(context).pop();
          }
        },
      ),
    );
  }
}

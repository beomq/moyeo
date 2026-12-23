import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/shopping_purchase_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:uuid/uuid.dart';

final shoppingListViewModelProvider =
    NotifierProvider.family<ShoppingListViewModel, List<ShoppingItem>, String>(
      ShoppingListViewModel.new,
    );

typedef ShoppingMoney = ({
  Map<String, int> catalog,
  Map<String, ShoppingPrices> prices,
});

final shoppingMoneyProvider = FutureProvider.autoDispose.family<ShoppingMoney, String>(
  (ref, trip) async {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    final items = ref.watch(shoppingListViewModelProvider(trip));
    var active = true;
    ref.onDispose(() => active = false);
    bool current() => active && viewer != null && ref.read(currentWorkspaceViewerProvider) == viewer;
    final result = await ref.watch(currencyCatalogProvider.future);
    if (!current() || result is! Success) throw ShoppingPurchaseRepository.stale;
    final catalog = result.when(
      success: (entries) => {for (final e in entries) if (e.active) e.code: e.exponent},
      failure: (e) => throw e,
    );
    final prices = ShoppingPurchaseRepository.prices(items, catalog);
    return (catalog: catalog, prices: prices);
  },
);

class ShoppingListViewModel extends FamilyNotifier<List<ShoppingItem>, String> {
  WorkspaceViewerIdentity? _session;
  WorkspaceViewerIdentity? get session => _session;

  @override
  List<ShoppingItem> build(String arg) {
    _session = ref.watch(currentWorkspaceViewerProvider);
    return const [];
  }

  void initialize(List<ShoppingItem> items) => state = items;

  ShoppingPurchaseRepository get _repo => ref.read(shoppingPurchaseRepositoryProvider);
  WorkspaceViewerIdentity? get _viewer => ref.read(currentWorkspaceViewerProvider);

  void _check(WorkspaceViewerIdentity? writer) {
    if (writer == null || writer != _viewer || writer != _session ||
        !ref.read(workspaceReadStatusProvider(arg)).canWrite(WorkspaceSection.shopping)) {
      throw ShoppingPurchaseRepository.stale;
    }
  }

  Future<void> _refresh(WorkspaceViewerIdentity writer, {bool expense = false}) async {
    if (_viewer != writer) throw ShoppingPurchaseRepository.stale;
    if (expense) ref.invalidate(myPageStatsProvider);
    if (_viewer != writer) throw ShoppingPurchaseRepository.stale;
    await ref.read(currentUserTripWorkspaceProvider(arg).notifier).refreshSections({
      WorkspaceSection.shopping,
      if (expense) WorkspaceSection.expenses,
    }, afterWrite: true);
    if (_viewer != writer) throw ShoppingPurchaseRepository.stale;
  }

  Future<PurchaseOutcome> submit({
    required WorkspaceViewerIdentity writer,
    required ShoppingItem item,
    required String base,
    required PurchaseInput input,
    required String key,
  }) async {
    _check(writer);
    if (item.tripId != arg || item.isPurchased) throw ShoppingPurchaseRepository.stale;
    final outcome = await _repo.purchase(
      item: item, viewer: writer.userId, base: base, input: input, key: key,
    );
    await _refresh(writer, expense: outcome == PurchaseOutcome.created);
    return outcome;
  }

  Future<void> togglePurchased(ShoppingItem item) async {
    final writer = _viewer;
    _check(writer);
    if (item.tripId != arg || !item.isPurchased) throw ShoppingPurchaseRepository.stale;
    await _repo.uncheck(item);
    await _refresh(writer!);
  }

  Future<void> save({
    required WorkspaceViewerIdentity writer,
    required ShoppingItem? item,
    required String name,
    required String category,
    required String? target,
    required String currency,
    required String? memo,
    File? imageFile,
  }) async {
    _check(writer);
    final id = item?.id ?? const Uuid().v4();
    var image = item?.imageUrl;
    if (imageFile != null) {
      final upload = await ref.read(tripRepositoryProvider).uploadShoppingImage(
        tripId: arg, itemId: id, file: imageFile,
      );
      image = upload.when(success: (path) => path, failure: (e) => throw e);
      _check(writer);
    }
    await _repo.saveItem(
      id: id, trip: arg, viewer: writer.userId, prior: item,
      name: name, category: category, target: target, currency: currency,
      memo: memo, image: image,
    );
    await _refresh(writer);
  }

  Future<void> deleteItem(String itemId) async {
    final writer = _viewer;
    _check(writer);
    await _repo.delete(state.singleWhere((item) => item.id == itemId));
    await _refresh(writer!);
  }

  // Legacy schedule wishlist signatures. Never send these doubles to the
  // private writer. New shopping screens pass exact decimal text to save/submit.
  Future<Result<ShoppingItem, Exception>> addItem({
    required String name, required String category, double? targetPrice,
    required String currency, String? memo, File? imageFile,
  }) async {
    final writer = _viewer;
    try {
      _check(writer);
      final result = await ref.read(tripRepositoryProvider).createShoppingItem(
        ShoppingItem(id: '', tripId: arg, name: name, category: category,
          targetPrice: targetPrice, currency: currency, memo: memo,
          createdBy: writer!.userId, createdAt: '', updatedAt: ''),
      );
      if (result is Success) await _refresh(writer);
      return result;
    } on Exception catch (e) {
      return Result.failure(e);
    }
  }

  Future<void> completePurchase(ShoppingItem item, double? price) async {
    final writer = _viewer;
    _check(writer);
    final money = await ref.read(shoppingMoneyProvider(arg).future);
    final digits = money.catalog[item.currency];
    if (digits == null) throw ShoppingPurchaseRepository.stale;
    final minor = shoppingMinor(price?.toString().replaceFirst(RegExp(r'\.0$'), '') ?? '', digits);
    await submit(writer: writer!, item: item, base: item.currency,
      input: (minor: minor, register: false, rate: null), key: const Uuid().v4());
  }

  Future<void> updateActualPrice(ShoppingItem item, double actualPrice) async {
    final writer = _viewer;
    _check(writer);
    final result = await ref.read(tripRepositoryProvider)
        .updateShoppingItem(item.copyWith(actualPrice: actualPrice));
    if (result is Success) await _refresh(writer!);
  }
}

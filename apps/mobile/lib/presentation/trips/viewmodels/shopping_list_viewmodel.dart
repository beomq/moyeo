import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'trip_workspace_viewmodel.dart';
import 'trip_workspace_state.dart';

class ShoppingListViewModel extends FamilyNotifier<List<ShoppingItem>, String> {
  late final TripRepository _tripRepository;

  @override
  List<ShoppingItem> build(String arg) {
    _tripRepository = sl<TripRepository>();
    return [];
  }

  String get tripId => arg;

  void initialize(List<ShoppingItem> items) {
    state = items;
  }

  // 아이템 등록
  Future<Result<ShoppingItem, Exception>> addItem({
    required String name,
    required String category,
    double? targetPrice,
    required String currency,
    String? memo,
  }) async {
    final newItem = ShoppingItem(
      id: '', // DB에서 생성됨
      tripId: tripId,
      name: name,
      category: category,
      targetPrice: targetPrice,
      currency: currency,
      memo: memo,
      isPurchased: false,
      createdBy: '', // DB에서 현재 로그인 사용자로 채움
      createdAt: '',
      updatedAt: '',
    );

    final result = await _tripRepository.createShoppingItem(newItem);
    result.when(
      success: (item) {
        state = [...state, item];
        // 워크스페이스 상태 업데이트
        _updateWorkspace();
      },
      failure: (_) {},
    );
    return result;
  }

  // 구매 상태 토글 (낙관적 업데이트)
  Future<void> togglePurchased(ShoppingItem item) async {
    final updatedItem = item.copyWith(isPurchased: !item.isPurchased);

    final previousState = state;
    state = state.map((i) => i.id == item.id ? updatedItem : i).toList();
    _updateWorkspace();

    final result = await _tripRepository.updateShoppingItem(updatedItem);
    result.when(
      success: (savedItem) {
        state = state.map((i) => i.id == item.id ? savedItem : i).toList();
        _updateWorkspace();
      },
      failure: (_) {
        state = previousState;
        _updateWorkspace();
      },
    );
  }

  // 실제 구매가 업데이트
  Future<void> updateActualPrice(ShoppingItem item, double actualPrice) async {
    final updatedItem = item.copyWith(actualPrice: actualPrice);

    final previousState = state;
    state = state.map((i) => i.id == item.id ? updatedItem : i).toList();
    _updateWorkspace();

    final result = await _tripRepository.updateShoppingItem(updatedItem);
    result.when(
      success: (savedItem) {
        state = state.map((i) => i.id == item.id ? savedItem : i).toList();
        _updateWorkspace();
      },
      failure: (_) {
        state = previousState;
        _updateWorkspace();
      },
    );
  }

  Future<void> completePurchase(ShoppingItem item, double? actualPrice) async {
    final updatedItem = item.copyWith(
      isPurchased: true,
      actualPrice: actualPrice,
    );

    final previousState = state;
    state = state.map((i) => i.id == item.id ? updatedItem : i).toList();
    _updateWorkspace();

    final result = await _tripRepository.updateShoppingItem(updatedItem);
    result.when(
      success: (savedItem) {
        state = state.map((i) => i.id == item.id ? savedItem : i).toList();
        _updateWorkspace();
      },
      failure: (_) {
        state = previousState;
        _updateWorkspace();
      },
    );
  }

  // 아이템 삭제 (낙관적 업데이트)
  Future<void> deleteItem(String itemId) async {
    final previousState = state;
    state = state.where((i) => i.id != itemId).toList();
    _updateWorkspace();

    final result = await _tripRepository.deleteShoppingItem(itemId);
    result.when(
      success: (_) {},
      failure: (_) {
        state = previousState;
        _updateWorkspace();
      },
    );
  }

  void _updateWorkspace() {
    final workspaceState = ref.read(tripWorkspaceViewModelProvider(tripId));
    workspaceState.whenOrNull(success: (workspace) {
      ref.read(tripWorkspaceViewModelProvider(tripId).notifier).state =
          TripWorkspaceState.success(workspace.copyWith(shoppingItems: state));
    });
  }
}

final shoppingListViewModelProvider =
    NotifierProvider.family<ShoppingListViewModel, List<ShoppingItem>, String>(
  ShoppingListViewModel.new,
);

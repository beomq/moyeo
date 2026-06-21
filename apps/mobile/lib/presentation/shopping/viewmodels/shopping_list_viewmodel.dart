import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';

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
    File? imageFile,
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

    await result.when(
      success: (created) async {
        if (imageFile != null) {
          final uploadResult = await _tripRepository.uploadShoppingImage(
            tripId: tripId,
            itemId: created.id,
            file: imageFile,
          );
          await uploadResult.when(
            success: (path) async {
              final updated = created.copyWith(imageUrl: path);
              final saveResult = await _tripRepository.updateShoppingItem(
                updated,
              );
              saveResult.when(
                success: (saved) {
                  state = [...state, saved];
                  _updateWorkspace();
                },
                failure: (e) {
                  debugPrint('[ShoppingList] image meta save failed: $e');
                  state = [...state, created];
                  _updateWorkspace();
                },
              );
            },
            failure: (e) {
              debugPrint('[ShoppingList] image upload failed: $e');
              state = [...state, created];
              _updateWorkspace();
            },
          );
        } else {
          state = [...state, created];
          _updateWorkspace();
        }
      },
      failure: (e) {
        debugPrint('[ShoppingList] create item failed: $e');
      },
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

  // 아이템 수정
  Future<Result<ShoppingItem, Exception>> updateItem({
    required ShoppingItem item,
    String? name,
    String? category,
    double? targetPrice,
    String? currency,
    String? memo,
    File? imageFile,
  }) async {
    String? imageUrl = item.imageUrl;
    if (imageFile != null) {
      final uploadResult = await _tripRepository.uploadShoppingImage(
        tripId: tripId,
        itemId: item.id,
        file: imageFile,
      );
      uploadResult.when(success: (path) => imageUrl = path, failure: (_) {});
    }

    final updatedItem = item.copyWith(
      name: name ?? item.name,
      category: category ?? item.category,
      targetPrice: targetPrice ?? item.targetPrice,
      currency: currency ?? item.currency,
      memo: memo ?? item.memo,
      imageUrl: imageUrl,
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
    return result;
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

  // 쇼핑 아이템을 개인 경비로 등록
  Future<Result<Expense, Exception>> convertToExpense({
    required ShoppingItem item,
    required String paidBy,
  }) async {
    final result = await _tripRepository.convertShoppingItemToExpense(
      item: item,
      paidBy: paidBy,
    );
    result.when(
      success: (_) {
        _updateWorkspace();
      },
      failure: (_) {},
    );
    return result;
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
    workspaceState.whenOrNull(
      success: (workspace) {
        ref
            .read(tripWorkspaceViewModelProvider(tripId).notifier)
            .state = TripWorkspaceState.success(
          workspace.copyWith(shoppingItems: state),
        );
      },
    );
  }
}

final shoppingListViewModelProvider =
    NotifierProvider.family<ShoppingListViewModel, List<ShoppingItem>, String>(
      ShoppingListViewModel.new,
    );

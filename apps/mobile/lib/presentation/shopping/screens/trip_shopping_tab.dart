import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/shopping_purchase_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/core/theme/press_mark.dart';

import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/presentation/shopping/viewmodels/shopping_list_viewmodel.dart';

// 새롭게 분리한 위젯 임포트
import 'package:moyeo/presentation/shopping/widgets/shopping_item_card.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_detail_dialog.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';

import 'package:moyeo/presentation/common_widgets/app_section_header.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_form_dialog.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class TripShoppingTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripShoppingTab({super.key, required this.workspace});

  @override
  ConsumerState<TripShoppingTab> createState() => _TripShoppingTabState();
}

class _TripShoppingTabState extends ConsumerState<TripShoppingTab> {
  String _selectedCategory = '전체';
  final List<String> _categories = ['전체', '음식', '선물', '화장품', '기념품', '기타'];

  @override
  void initState() {
    super.initState();
    _initShoppingList();
  }

  @override
  void didUpdateWidget(covariant TripShoppingTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace.trip.id != _trip ||
        oldWidget.workspace.shoppingItems != widget.workspace.shoppingItems) {
      _initShoppingList();
    }
  }

  void _initShoppingList() {
    final trip = _trip;
    final session = _vm.session;
    Future.microtask(() {
      if (!mounted || trip != _trip || session != _vm.session) return;
      _vm.initialize(widget.workspace.shoppingItems);
    });
  }

  void _selectCategory(String category) {
    if (_selectedCategory == category) return;
    setState(() {
      _selectedCategory = category;
    });
  }

  String _getCategoryName(String cat) {
    switch (cat.toLowerCase().trim()) {
      case 'food':
      case '음식':
        return '음식';
      case 'gift':
      case '선물':
        return '선물';
      case 'cosmetics':
      case '화장품':
        return '화장품';
      case 'souvenir':
      case '기념품':
        return '기념품';
      case 'etc':
      case '기타':
        return '기타';
      default:
        return cat.isNotEmpty ? cat : '기타';
    }
  }

  bool _busy = false;
  String get _trip => widget.workspace.trip.id;
  ShoppingListViewModel get _vm => ref.read(shoppingListViewModelProvider(_trip).notifier);

  Future<void> _open({ShoppingItem? item, bool purchase = false}) async {
    if (_busy) return;
    final trip = _trip;
    final writer = ref.read(currentWorkspaceViewerProvider);
    final feedback = _ShoppingFeedback(context, trip, writer);
    final status = ref.read(workspaceReadStatusProvider(trip));
    if (writer == null || !status.canWrite(WorkspaceSection.shopping) ||
        !status.canWrite(WorkspaceSection.members) || !status.canWrite(WorkspaceSection.metadata)) {
      feedback.show(status.savedButRefreshFailed ? '저장됐습니다. 목록을 다시 불러와 주세요.' : '최신 목록을 먼저 불러와 주세요.',
          retry: status.failed.isNotEmpty, reload: true);
      return;
    }
    final role = widget.workspace.members.where((m) =>
        m.id == writer.userId && m.status == 'accepted').firstOrNull?.role;
    if (role == null) {
      feedback.show('여행 참여 정보를 확인해 주세요.', reload: true);
      return;
    }
    final base = widget.workspace.trip.baseCurrency;
    bool current() => mounted && _trip == trip && ref.read(currentWorkspaceViewerProvider) == writer;
    _busy = true;
    try {
      PurchaseOutcome? outcome;
      if (purchase && item != null && item.isPurchased) {
        await _vm.togglePurchased(item);
        outcome = PurchaseOutcome.unchecked;
      } else {
        final subscription = ref.listenManual(shoppingMoneyProvider(trip), (_, _) {});
        try {
          final money = await ref.read(shoppingMoneyProvider(trip).future);
          if (!mounted || !current()) return;
          final prices = money.prices[item?.id];
          if (item != null &&
              ((item.hasTarget && prices?.target == null) ||
               (item.hasActual && prices?.actual == null))) {
            throw const ShoppingFailure('저장된 가격과 통화 자릿수를 확인해 주세요.');
          }
          if (purchase && !money.catalog.containsKey(item?.currency)) {
            throw const ShoppingFailure('사용할 수 없는 통화입니다. 항목을 수정해 주세요.');
          }
          outcome = await showDialog<PurchaseOutcome>(
            context: context, barrierDismissible: false,
            builder: (ctx) => Consumer(builder: (context, dialogRef, _) {
              if (!_ownsDialog(ctx, dialogRef, writer, trip, host: purchase ? feedback.scaffold : null)) {
                return const SizedBox.shrink();
              }
              if (purchase && item != null) {
                return ShoppingPurchaseDialog(
                  item: item, initialPrice: prices?.actual ?? prices?.target,
                  exponent: money.catalog[item.currency], base: base,
                  canRegister: role == 'owner' || role == 'editor',
                  submit: (input, key) async {
                    if (!current()) throw ShoppingPurchaseRepository.stale;
                    try {
                      return await _vm.submit(writer: writer, item: item, base: base, input: input, key: key);
                    } on ShoppingFailure catch (error) {
                      if (current() && error == ShoppingPurchaseRepository.stale) {
                        await ref.read(currentUserTripWorkspaceProvider(trip).notifier)
                            .refreshSections({WorkspaceSection.shopping, WorkspaceSection.members, WorkspaceSection.metadata});
                      }
                      rethrow;
                    }
                  },
                );
              }
              return ShoppingFormDialog(
                item: item, target: prices?.target, catalog: money.catalog,
                tripBaseCurrency: base, categories: _categories,
                onSave: (name, category, target, currency, memo, file) async {
                  if (!current()) throw ShoppingPurchaseRepository.stale;
                  await _vm.save(writer: writer, item: item, name: name, category: category,
                      target: target, currency: currency, memo: memo.isEmpty ? null : memo, imageFile: file);
                },
              );
            }),
          );
        } finally {
          subscription.close();
        }
      }
      if (outcome == null && !current()) return;
      final text = switch (outcome) {
        PurchaseOutcome.purchased => '구매를 기록했습니다.',
        PurchaseOutcome.created => '구매와 개인 지출을 저장했습니다.',
        PurchaseOutcome.linked => '이미 등록한 개인 지출을 유지했습니다. 새 구매는 다른 항목으로 추가해 주세요.',
        PurchaseOutcome.unchecked => '구매 표시를 해제했습니다. 등록한 지출은 삭제되지 않습니다.',
        null => '',
      };
      feedback.saved(text);
    } on Exception catch (error) {
      if (current()) feedback.show(error is ShoppingFailure ? error.message : '목록을 확인하지 못했습니다.', reload: true);
    } finally {
      _busy = false;
    }
  }

  bool _ownsDialog(BuildContext ctx, WidgetRef dialogRef, WorkspaceViewerIdentity writer, String trip,
      {ScaffoldState? host}) {
    if (dialogRef.watch(currentWorkspaceViewerProvider) == writer &&
        (mounted ? _trip == trip : host?.mounted == true)) {
      return true;
    }
    final route = ModalRoute.of(ctx);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
    });
    return false;
  }

  void _showDetailDialog(BuildContext context, ShoppingItem item) {
    final writer = ref.read(currentWorkspaceViewerProvider);
    if (writer == null) return;
    final feedback = _ShoppingFeedback(context, item.tripId, writer);
    showDialog(
      context: context,
      builder: (dialogContext) => Consumer(builder: (_, dialogRef, _) {
        if (!_ownsDialog(dialogContext, dialogRef, writer, item.tripId)) return const SizedBox.shrink();
        return ShoppingDetailDialog(
          item: item,
          onEdit: () {
            if (!mounted || ref.read(currentWorkspaceViewerProvider) != writer) return;
            Navigator.pop(dialogContext);
            _open(item: item);
          },
          onDelete: () async {
            if (!mounted || ref.read(currentWorkspaceViewerProvider) != writer) return;
            try {
              await _vm.deleteItem(item.id);
              if (dialogContext.mounted && ModalRoute.of(dialogContext)?.isCurrent == true) {
                Navigator.pop(dialogContext);
              }
            } on Exception {
              if (mounted && ref.read(currentWorkspaceViewerProvider) == writer) {
                feedback.show('삭제하지 못했습니다.', reload: true);
              }
            }
          },
        );
      }),
    );
  }

  void _onPurchasedToggle(ShoppingItem item) {
    _open(item: item, purchase: true);
  }

  Widget _buildShoppingList(
    BuildContext context,
    List<ShoppingItem> pendingItems,
    List<ShoppingItem> purchasedItems,
  ) {
    return ListView.builder(
      key: PageStorageKey(
        'shopping_list_${widget.workspace.trip.id}_$_selectedCategory',
      ),
      primary: true,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s16,
        AppSpacing.s16,
        AppSpacing.s16,
        96,
      ),
      itemCount:
          (pendingItems.isNotEmpty ? pendingItems.length + 1 : 0) +
          (purchasedItems.isNotEmpty ? purchasedItems.length + 1 : 0) +
          (pendingItems.isNotEmpty && purchasedItems.isNotEmpty ? 1 : 0),
      itemBuilder:
          (context, index) => _buildShoppingListItem(
            context,
            index,
            pendingItems,
            purchasedItems,
          ),
    );
  }

  Widget _buildShoppingListItem(
    BuildContext context,
    int index,
    List<ShoppingItem> pendingItems,
    List<ShoppingItem> purchasedItems,
  ) {
    var offset = 0;
    if (pendingItems.isNotEmpty) {
      if (index == offset) {
        return AppSectionHeader(
          title: '살 것 (${pendingItems.length})',
          style: AppSectionHeaderStyle.caption,
          padding: const EdgeInsets.only(
            left: AppSpacing.s4,
            bottom: AppSpacing.s8,
          ),
        );
      }
      offset++;
      if (index < offset + pendingItems.length) {
        final item = pendingItems[index - offset];
        return _card(item);
      }
      offset += pendingItems.length;
    }
    if (pendingItems.isNotEmpty && purchasedItems.isNotEmpty) {
      if (index == offset) return Gaps.h24;
      offset++;
    }
    if (purchasedItems.isNotEmpty) {
      if (index == offset) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSectionHeader(
              title: '구매 완료 (${purchasedItems.length})',
              style: AppSectionHeaderStyle.caption,
              padding: const EdgeInsets.only(left: AppSpacing.s4),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s4,
                AppSpacing.s2,
                0,
                AppSpacing.s8,
              ),
              child: Text(
                '구매 표시를 해제해도 등록한 지출은 남아요.',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ),
          ],
        );
      }
      offset++;
      final item = purchasedItems[index - offset];
      return _card(item);
    }
    return const SizedBox.shrink();
  }

  Widget _card(ShoppingItem item) => ShoppingItemCard(
    item: item,
    prices: _prices[item.id],
    onTap: () => _showDetailDialog(context, item),
    onPurchasedToggle: () => _onPurchasedToggle(item),
  );

  Map<String, ShoppingPrices> _prices = const {};

  @override
  Widget build(BuildContext context) {
    final tripId = widget.workspace.trip.id;
    final shoppingItems = ref.watch(shoppingListViewModelProvider(tripId));
    _prices = shoppingItems.any((i) => i.hasActual || i.hasTarget)
        ? ref.watch(shoppingMoneyProvider(tripId)).asData?.value.prices ?? const {}
        : const {};
    final colors = AppColors.of(context);

    // 카테고리 필터링 적용
    final filteredItems =
        _selectedCategory == '전체'
            ? shoppingItems
            : shoppingItems
                .where(
                  (item) =>
                      _getCategoryName(item.category) == _selectedCategory,
                )
                .toList();

    // 구매 완료와 미완료 분류
    final pendingItems =
        filteredItems.where((item) => !item.isPurchased).toList();
    final purchasedItems =
        filteredItems.where((item) => item.isPurchased).toList();

    return Material(
      color: colors.background,
      child: Stack(
        children: [
          Column(
            children: [
              // 카테고리 필터 바. 위아래 8 가운데 5는 칩이 함께 눌리는 자리다.
              Container(
                height: 50,
                color: colors.surface,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                    vertical: 3,
                  ),
                  itemCount: _categories.length,
                  itemBuilder: (context, index) {
                    final cat = _categories[index];
                    final isSelected = cat == _selectedCategory;
                    return Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.s8),
                      child: PressInk(
                        onTap: () => _selectCategory(cat),
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        decoration: BoxDecoration(
                          color:
                              isSelected
                                  ? colors.primary
                                  : colors.catBackground,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s12,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            cat,
                            style: AppTextStyles.caption.copyWith(
                              fontWeight:
                                  isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                              color:
                                  isSelected
                                      ? Colors.white
                                      : colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              Expanded(
                child:
                    filteredItems.isEmpty
                        ? AppEmptyState(
                          icon: Icons.shopping_cart_outlined,
                          title: '쇼핑 목록이 비어있습니다.',
                        )
                        : _buildShoppingList(
                          context,
                          pendingItems,
                          purchasedItems,
                        ),
              ),
            ],
          ),
          Positioned(
            right: AppSpacing.s16,
            bottom: AppSpacing.s24 + MediaQuery.paddingOf(context).bottom,
            child: StrongPressMark(
              child: FloatingActionButton(
                heroTag: 'shopping_fab_${widget.workspace.trip.id}',
                onPressed: () => _open(),
                backgroundColor: colors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: AppDecorations.borderLarge,
                ),
                child: const Icon(Icons.add),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// afterWrite replaces the shopping tab with a loader. The workspace Scaffold
// survives that frame, but not replacement of the viewer/trip keyed shell.
class _ShoppingFeedback {
  _ShoppingFeedback(BuildContext context, this.trip, this.writer)
      : scaffold = Scaffold.of(context),
        route = ModalRoute.of(context),
        container = ProviderScope.containerOf(context, listen: false);

  final ScaffoldState scaffold;
  final ModalRoute<dynamic>? route;
  final ProviderContainer container;
  final String trip;
  final WorkspaceViewerIdentity? writer;

  bool get _active => scaffold.mounted && route?.isActive == true &&
      container.read(currentWorkspaceViewerProvider) == writer;
  bool get current => _active && route?.isCurrent == true;

  void saved(String text) {
    if (!current) return;
    final failed = container.read(workspaceReadStatusProvider(trip)).savedButRefreshFailed;
    if (failed || text.isNotEmpty) {
      show(failed ? '$text 저장됐지만 목록을 불러오지 못했습니다.' : text, retry: failed);
    }
  }

  void show(String message, {bool retry = false, bool reload = false}) {
    // A failed delete can leave its detail dialog over the workspace.
    if (!_active || (!reload && !current)) return;
    final messenger = ScaffoldMessenger.of(scaffold.context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      content: Consumer(builder: (context, ref, _) {
        final here = ModalRoute.of(context);
        if (ref.watch(currentWorkspaceViewerProvider) == writer &&
            here == route && (reload || here?.isCurrent == true) && scaffold.mounted) {
          return Text(message);
        }
        // A shared messenger can carry a visible snack to the next route.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && messenger.mounted && !current) {
            messenger.removeCurrentSnackBar();
          }
        });
        return const SizedBox.shrink();
      }),
      action: !retry && !reload ? null : SnackBarAction(
        label: '새로고침',
        onPressed: () {
          if (!current) return;
          final vm = container.read(currentUserTripWorkspaceProvider(trip).notifier);
          if (retry) {
            vm.retryFailedReads();
          } else {
            container.invalidate(currencyCatalogProvider);
            vm.refreshSections({WorkspaceSection.shopping, WorkspaceSection.members, WorkspaceSection.metadata});
          }
        },
      ),
    ));
  }
}

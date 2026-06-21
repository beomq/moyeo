import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'trip_workspace_viewmodel.dart';

class TripScheduleViewModel extends FamilyNotifier<List<ScheduleItem>, String> {
  late final TripRepository _tripRepository;

  @override
  List<ScheduleItem> build(String arg) {
    _tripRepository = sl<TripRepository>();
    return [];
  }

  String get tripId => arg;

  // 일정 데이터 초기 주입
  void initialize(List<ScheduleItem> schedules) {
    final sorted = List<ScheduleItem>.from(schedules)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    state = sorted;
  }

  // 특정 날짜 내에서 드래그 앤 드롭 순서 변경 (낙관적 업데이트 + DB 동기화)
  Future<void> reorderSchedulesInDay(String dayStr, int oldIndex, int newIndex) async {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }

    if (oldIndex == newIndex) return;

    final allList = List<ScheduleItem>.from(state);
    
    // 1) 해당 날짜에 할당된 '확정' 일정만 필터링하여 정렬
    //    (위시리스트는 startAt이 여행 시작일이라 첫날 그룹에 섞일 수 있으므로 제외)
    final dayList = allList
        .where((s) => s.status == 'confirmed' && s.startAt.startsWith(dayStr))
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    if (oldIndex >= dayList.length || newIndex >= dayList.length) return;

    // 2) 필터링된 하위 리스트 내에서 이동
    final moved = dayList.removeAt(oldIndex);
    dayList.insert(newIndex, moved);

    // 3) 해당 날짜 아이템들의 sortOrder 재할당 (1-based index)
    final List<Map<String, dynamic>> dbUpdates = [];
    final Map<String, int> newOrders = {};

    for (int i = 0; i < dayList.length; i++) {
      final item = dayList[i];
      final newOrder = i + 1;
      newOrders[item.id] = newOrder;
      dbUpdates.add({'id': item.id, 'sort_order': newOrder});
    }

    // 4) 로컬 전체 리스트 상태에서 해당 날짜 아이템들의 sortOrder 업데이트
    final updatedAllList = allList.map((item) {
      if (newOrders.containsKey(item.id)) {
        return item.copyWith(sortOrder: newOrders[item.id]!);
      }
      return item;
    }).toList();

    // 5) 즉시 로컬 상태 갱신 (정렬 적용)
    state = updatedAllList..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    // 6) 백그라운드 DB 갱신
    final result = await _tripRepository.updateSchedulesOrder(dbUpdates);
    
    result.when(
      success: (_) {
        ref.read(tripWorkspaceViewModelProvider(tripId).notifier).loadWorkspace(tripId, includePhotos: false);
      },
      failure: (error) {
        ref.read(tripWorkspaceViewModelProvider(tripId).notifier).loadWorkspace(tripId, includePhotos: false);
      },
    );
  }
}

// Riverpod NotifierProvider.family 정의
final tripScheduleViewModelProvider = NotifierProvider.family<TripScheduleViewModel, List<ScheduleItem>, String>(
  TripScheduleViewModel.new,
);

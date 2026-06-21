import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';

class NotificationViewModel extends Notifier<List<NotificationItem>> {
  late final TripRepository _tripRepository;

  @override
  List<NotificationItem> build() {
    _tripRepository = sl<TripRepository>();
    loadNotifications();
    return [];
  }

  Future<void> loadNotifications() async {
    final result = await _tripRepository.listNotifications();
    result.when(
      success: (list) {
        state = list;
      },
      failure: (_) {
        // 에러 시 비우거나 기존 상태 유지
      },
    );
  }

  Future<void> markAsRead(String notificationId) async {
    final previousState = state;
    state =
        state
            .map((n) => n.id == notificationId ? n.copyWith(isRead: true) : n)
            .toList();

    final result = await _tripRepository.markNotificationAsRead(notificationId);
    result.when(
      success: (_) {},
      failure: (_) {
        state = previousState;
      },
    );
  }

  Future<void> deleteNotification(String notificationId) async {
    final previousState = state;
    state = state.where((n) => n.id != notificationId).toList();

    final result = await _tripRepository.deleteNotification(notificationId);
    result.when(
      success: (_) {},
      failure: (_) {
        state = previousState;
      },
    );
  }
}

final notificationViewModelProvider =
    NotifierProvider<NotificationViewModel, List<NotificationItem>>(
      NotificationViewModel.new,
    );

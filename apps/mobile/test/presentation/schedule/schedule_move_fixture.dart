part of 'schedule_move_test.dart';

const _day = '2026-03-07';
const _next = '2026-03-08';
const _event = ScheduleItem(
  id: 'visit',
  tripId: 'trip',
  title: '박물관',
  description: 'memo',
  startAt: '${_day}T14:00:00Z',
  endAt: '${_day}T15:00:00Z',
  sortOrder: 8,
  createdBy: 'owner',
  status: 'confirmed',
  localStartDate: _day,
  localEndDate: _day,
  localStartTime: '09:00:00',
  localEndTime: '10:00:00',
  timezone: 'America/New_York',
  endTimezone: 'America/New_York',
);

class _City extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) => GlobalItineraryState(
    scope: 'city',
    schedules: [
      GlobalSchedule.fromJson({
        'id': _event.id,
        'trip_id': tripId,
        'title': '박물관',
        'sort_order': 8,
        'created_by': 'owner',
        'created_at': 'now',
        'updated_at': 'now',
        'status': 'confirmed',
        'local_start_date': _day,
        'local_end_date': _day,
        'start_at': _event.startAt,
        'end_at': _event.endAt,
        'timezone': _event.timezone,
        'end_timezone': _event.endTimezone,
        'local_start_time': _event.localStartTime,
        'local_end_time': _event.localEndTime,
      }),
    ],
  );
}

class _Workspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) => const TripWorkspaceState.success(
    TripWorkspace(
      trip: Trip(
        id: 'trip',
        title: 'NY',
        startDate: _day,
        endDate: _next,
        description: '',
        baseCurrency: 'KRW',
      ),
      members: [],
      schedules: [_event],
      places: [],
      photos: [],
      scheduleVotes: [],
      shoppingItems: [],
      expenses: [],
    ),
  );

  @override
  Future<Result<TripWorkspace, Exception>> ensureHome() async =>
      Result.success(state.whenOrNull(success: (workspace) => workspace)!);

  @override
  void replaceWorkspace(TripWorkspace workspace) {
    state = TripWorkspaceState.success(workspace);
  }
}

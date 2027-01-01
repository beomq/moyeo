import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/place_clock.dart';
import 'package:moyeo/core/util/trip_timing.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart'
    show placeClockProvider;
import 'package:moyeo/presentation/dashboard/viewmodels/today_schedule_projection.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart'
    show scheduleClockProvider;

/// 여행 화면 전체에 같은 지금과 여행하는 곳의 시계를 건넨다. 일정이 시작하거나 날짜가 바뀌는 다음
/// 순간에 한 번, 그리고 앱으로 돌아왔을 때 다시 그린다.
class TripClock extends ConsumerStatefulWidget {
  const TripClock({super.key, required this.workspace, required this.builder});

  final TripWorkspace workspace;
  final Widget Function(
    BuildContext context,
    TripTiming timing,
    PlaceClock clock,
  )
  builder;

  @override
  ConsumerState<TripClock> createState() => _TripClockState();
}

class _TripClockState extends ConsumerState<TripClock> {
  late final AppLifecycleListener _lifecycle;
  Timer? _nextChange;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _look);
  }

  @override
  void dispose() {
    _nextChange?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _look() => setState(() {});

  void _waitForNextChange(TripTiming timing, PlaceClock clock) {
    _nextChange?.cancel();
    if (timing.phase == TripPhase.after || timing.phase == TripPhase.unknown) {
      return;
    }
    final now = timing.now;
    final tomorrow = dayIn(null, now).add(const Duration(days: 1));
    DateTime? next;
    for (final change in [
      instantIn(null, tomorrow, '00:00', now),
      clock.nextMidnight(now),
      if (timing.phase == TripPhase.during)
        nextScheduleChange(widget.workspace, now: now, clock: clock),
    ]) {
      if (change != null && (next == null || change.isBefore(next))) {
        next = change;
      }
    }
    if (next != null) _nextChange = Timer(next.difference(now), _look);
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.workspace.trip;
    final clock =
        ref.watch(placeClockProvider(trip.id)).valueOrNull ?? PlaceClock.phone;
    final now = ref.watch(scheduleClockProvider)();
    final timing = TripTiming.of(
      startDate: trip.startDate,
      endDate: trip.endDate,
      now: now,
      there: clock.today(now),
    );
    _waitForNextChange(timing, clock);
    return widget.builder(context, timing, clock);
  }
}

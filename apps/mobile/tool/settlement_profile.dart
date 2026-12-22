// fvm flutter run --profile -d "$DEVICE" -t tool/settlement_profile.dart
import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_tab.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/personal_visit_map_screen.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import 'profile_support/fixture.dart';

void main() {
  if (!kProfileMode) throw StateError('Requires a native --profile run');
  HttpOverrides.runZoned(() {
    late final ProfileFixture fixture;
    http.runWithClient(() {
      WidgetsFlutterBinding.ensureInitialized();
      fixture = ProfileFixture();
      runApp(SettlementProfile(fixture: fixture));
    }, () => fixture);
  }, createHttpClient: (_) => throw StateError('Sockets disabled'));
}

typedef Receipt = Map<String, Object?>;

void _log(Receipt event) =>
    debugPrintSynchronously('PROFILE ${jsonEncode(event)}');

/// Nearest rank, using all frames in the measurement window, not only the
/// first meaningful ones. Build and raster run on separate threads.
Receipt summarizeFrames(
  List<int> latencies,
  List<FrameTiming> frames,
  double hz,
) {
  if (latencies.isEmpty || frames.isEmpty || !hz.isFinite || hz <= 0) {
    throw ArgumentError('No usable profile window');
  }
  int rank(Iterable<int> data, double fraction) {
    final sorted = data.toList()..sort();
    return sorted[(sorted.length * fraction).ceil() - 1];
  }

  final budget = Duration.microsecondsPerSecond / hz;
  final over = frames.where((f) =>
      f.buildDuration.inMicroseconds > budget ||
      f.rasterDuration.inMicroseconds > budget);
  return {
    'samples': latencies.length,
    'frames': frames.length,
    'p50Us': rank(latencies, .50),
    'p95Us': rank(latencies, .95),
    'uiP95Us': rank(frames.map((f) => f.buildDuration.inMicroseconds), .95),
    'rasterP95Us': rank(frames.map((f) => f.rasterDuration.inMicroseconds), .95),
    'overBudgetRatio': over.length / frames.length,
  };
}

enum _Target {
  home(0),
  expenses(2),
  schedule(1),
  photos(3),
  shopping(4),
  picker(null),
  map(null);

  const _Target(this.tab);
  final int? tab;

  bool matches(Widget widget, int visits) {
    final text = widget is Text ? widget.data : null;
    return switch (this) {
      home => widget is DashboardDdayHeader,
      expenses => text == '경비 지출 내역',
      schedule => text == '공원 산책',
      photos => text?.startsWith('업로드된 사진이 없습니다.') ?? false,
      shopping => text == '기념 엽서',
      picker => text == '도쿄',
      map => visits == 0
          ? text == '아직 색칠한 나라가 없어요'
          : widget is CustomPaint &&
              widget.painter is CountryVisitMapPainter &&
              (widget.painter as CountryVisitMapPainter).cityMarkers.length ==
                  visits,
    };
  }
}

typedef _Step = ({_Target target, String phase, int round, int visits});

class SettlementProfile extends StatefulWidget {
  const SettlementProfile({
    super.key,
    required this.fixture,
    this.warmups = 5,
    this.rounds = 30,
    this.emit = _log,
  });

  final ProfileFixture fixture;
  final int warmups;
  final int rounds;
  final void Function(Receipt) emit;

  @override
  State<SettlementProfile> createState() => _SettlementProfileState();
}

class _SettlementProfileState extends State<SettlementProfile>
    with WidgetsBindingObserver {
  final _binding = WidgetsBinding.instance;
  final _frames = <FrameTiming>[];
  final _samples = <Receipt>[];
  late final _steps = _sequence().iterator;
  late _Step _step;
  late int _started;
  Timer? _timeout;
  bool _stopped = false;
  bool _draining = false;
  WorkspaceTabBar? _bar;

  Iterable<_Step> _sequence() sync* {
    yield (target: _Target.home, phase: 'cold', round: 0, visits: 0);
    for (var i = 1 - widget.warmups; i <= widget.rounds; i++) {
      for (final target in const [
        _Target.expenses, _Target.schedule, _Target.photos,
        _Target.shopping, _Target.home,
      ]) {
        yield (target: target, phase: i <= 0 ? 'warmup' : 'warm', round: i, visits: 0);
      }
    }
    yield (target: _Target.picker, phase: 'cold', round: 0, visits: 0);
    for (final visits in [0, 1, 1001]) {
      for (var i = 0; i < widget.rounds; i++) {
        yield (target: _Target.map, phase: i == 0 ? 'cold' : 'warm', round: i, visits: visits);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _binding.addObserver(this);
    _binding.addTimingsCallback(_timings);
    _next();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _abort('interrupted');
  }

  void _stop() {
    _stopped = true;
    _timeout?.cancel();
    _binding.removeObserver(this);
    _binding.removeTimingsCallback(_timings);
  }

  @override
  void dispose() {
    if (!_stopped) _stop();
    super.dispose();
  }

  void _abort(String reason) {
    if (_stopped) return;
    _stop();
    widget.emit({
      'error': reason,
      'completedSamples': _samples.length,
      'callsByRoute': widget.fixture.calls,
    });
    throw StateError('Incomplete profile: $reason');
  }

  void _next() {
    if (_stopped) return;
    _timeout?.cancel();
    if (!_steps.moveNext()) {
      if (!kProfileMode) {
        _stop();
        return;
      }
      _draining = true;
      _timeout = Timer(const Duration(seconds: 10), () => _abort('no timings'));
      _finishIfReady();
      return;
    }
    _step = _steps.current;
    final target = _step.target;
    _timeout = Timer(const Duration(seconds: 10), () => _abort(target.name));
    widget.fixture.visits = _step.visits;
    _started = Timeline.now;
    if (target.tab == null) {
      setState(() {});
    } else if (_samples.isNotEmpty) {
      // Same callback as WorkspaceTabBar's GestureDetector. Excludes touch
      // recognition latency; start before setState, never after the build.
      _bar!.onTabSelected(target.tab!);
    }
    _binding.addPostFrameCallback(_observe);
  }

  void _observe(Duration _) {
    if (_stopped) return;
    if (widget.fixture.rejected != 0) return _abort('unexpected request');
    final target = _step.target;
    final stamp = Timeline.now;
    _bar = null;
    var content = false;
    void visit(Element element) {
      final child = element.widget;
      // IndexedStack keeps the other tabs laid out, even when not painted.
      if ((child is TripDashboardTab && target != _Target.home) ||
          (child is TripExpensesTab && target != _Target.expenses) ||
          (child is TripScheduleTab && target != _Target.schedule) ||
          (child is Offstage && child.offstage)) {
        return;
      }
      if (child is WorkspaceTabBar) _bar = child;
      if (target.matches(child, _step.visits)) {
        final box = element.findRenderObject();
        content = box is RenderBox && box.hasSize && !box.size.isEmpty;
      }
      if (!content || (target.tab != null && _bar == null)) {
        element.visitChildren(visit);
      }
    }
    context.visitChildElements(visit);
    if (!content || (target.tab != null && _bar?.selectedIndex != target.tab)) {
      _binding.addPostFrameCallback(_observe);
      return;
    }
    final fixture = widget.fixture;
    final sample = <String, Object?>{
      'mode': kProfileMode ? 'profile' : 'debug',
      'phase': _step.phase,
      'round': _step.round,
      'target': target.name,
      if (target == _Target.map) 'visits': _step.visits,
      'inputUs': _started,
      'postFrameUs': stamp - _started,
      'vsyncUs': _binding.currentSystemFrameTimeStamp.inMicroseconds,
      'calls': fixture.attempts,
      'requestBytes': fixture.requestBytes,
      'responseBytes': fixture.responseBytes,
    };
    _samples.add(sample);
    widget.emit(sample);
    // Give post-frame loaders a frame before starting the next input.
    _binding.addPostFrameCallback((_) => _next());
    _binding.scheduleFrame();
  }

  void _timings(List<FrameTiming> frames) {
    _frames.addAll(frames);
    if (_draining) _finishIfReady();
  }

  void _finishIfReady() {
    if (_stopped || !kProfileMode) return;
    final byVsync = {
      for (final f in _frames) f.timestampInMicroseconds(FramePhase.vsyncStart): f,
    };
    if (!byVsync.containsKey(_samples.last['vsyncUs'])) return;
    if (widget.fixture.rejected != 0) return _abort('unexpected request');
    final hz = View.of(context).display.refreshRate;
    if (!hz.isFinite || hz <= 0) return _abort('missing refresh rate');
    for (final sample in _samples) {
      final frame = byVsync[sample['vsyncUs']];
      if (frame == null) return _abort('missing content frame');
      final latency = frame.timestampInMicroseconds(FramePhase.rasterFinish) -
          (sample['inputUs']! as int);
      if (latency < 0) return _abort('clock mismatch');
      sample['rasterLatencyUs'] = latency;
      widget.emit({...sample, 'event': 'raster'});
    }
    for (final frame in _frames) {
      widget.emit({
        'event': 'frame',
        'vsyncUs': frame.timestampInMicroseconds(FramePhase.vsyncStart),
        'uiUs': frame.buildDuration.inMicroseconds,
        'rasterUs': frame.rasterDuration.inMicroseconds,
      });
    }
    for (final visits in [null, 0, 1, 1001]) {
      final window = _samples.where((s) => visits == null
          ? s['phase'] == 'warm' && s['target'] != 'map'
          : s['visits'] == visits);
      final start = window.first['inputUs']! as int;
      final end = window.last['vsyncUs']! as int;
      widget.emit({
        'event': 'summary',
        'scope': visits == null ? 'warm-tabs' : 'map-$visits',
        ...summarizeFrames(
          window.map((s) => s['rasterLatencyUs']! as int).toList(),
          _frames.where((frame) {
            final vsync = frame.timestampInMicroseconds(FramePhase.vsyncStart);
            return frame.timestampInMicroseconds(FramePhase.buildStart) >= start &&
                vsync <= end;
          }).toList(),
          hz,
        ),
      });
    }
    _stop();
    widget.emit({
      'event': 'complete',
      'fixture': 'synthetic-v1',
      'platform': Platform.operatingSystem,
      'hz': hz,
      'samples': _samples.length,
      'callsByRoute': widget.fixture.calls,
    });
  }

  @override
  Widget build(BuildContext context) {
    final fixture = widget.fixture;
    return ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((_) => const User(
          id: profileViewer,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-07-16T00:00:00Z',
        )),
        currentWorkspaceViewerProvider.overrideWith(
          (_) => const WorkspaceViewerIdentity(userId: profileViewer, generation: 1),
        ),
        workspaceCacheStoreProvider.overrideWithValue(fixture.cache),
        scheduleSetupStoreProvider.overrideWith((_) async => fixture.cache),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: switch (_step.target) {
          _Target.picker => const GlobalCityPickerScreen(),
          _Target.map => ProviderScope(
            key: ValueKey(_step),
            overrides: [
              visitMapControllerProvider.overrideWith(VisitMapController.new),
            ],
            child: const PersonalVisitMapScreen(),
          ),
          _ => const TripWorkspaceScreen(tripId: profileTrip),
        },
      ),
    );
  }
}

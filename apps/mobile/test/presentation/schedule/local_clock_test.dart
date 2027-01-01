import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/global_itinerary/schedule_context_editor_controller.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/schedule_context_editor.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import '../../../tool/profile_support/fixture.dart';
import '../../support/golden_fonts.dart';
import '../dashboard/home_phase_fixture.dart';

class _Server extends HomeServer {
  _Server() {
    schedules = [
      visit(2, '10:00', '다른 일정'),
      {
        ...visit(1, '09:30', '아침 산책'),
        'stop_id': 'stop',
        'local_end_date': '2026-12-28',
        'local_end_time': '12:15:37.123',
        'end_timezone': 'Asia/Tokyo',
      },
    ];
  }

  final writes = <Map<String, dynamic>>[];
  bool refuse = false;
  bool failStops = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (failStops && request.url.pathSegments.last == 'trip_stops') {
      return http.StreamedResponse(
        Stream.value(utf8.encode('{"message":"offline"}')),
        400,
        headers: const {'content-type': 'application/json'},
        request: request,
      );
    }
    if (request.url.pathSegments.last != 'upsert_schedule_context') {
      return super.send(request);
    }
    final data = jsonDecode((request as http.Request).body) as Map<String, dynamic>;
    writes.add(data);
    if (refuse) {
      return http.StreamedResponse(
        Stream.value(utf8.encode('{"message":"refused"}')),
        400,
        headers: const {'content-type': 'application/json'},
        request: request,
      );
    }
    final row = schedules.singleWhere((item) => item['id'] == data['p_schedule_id']);
    row['local_start_time'] = data['p_local_start_time'];
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(row))),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );
  }
}

void main() {
  setUpAll(loadGoldenFonts);
  const size = Size(390, 844);

  for (final scenario in ['열기 전 변경', '입력 중 변경', '구간 조회 실패', '종료 추가']) {
    testWidgets('상세 시계 재확인: $scenario', (tester) async {
      final server = (await tester.runAsync(() async => _Server()))!;
      addTearDown(server.dispose);
      final row = server.schedules.last;
      if (scenario == '종료 추가') {
        row.remove('local_end_date');
        row.remove('local_end_time');
        row.remove('end_timezone');
      }
      await http.runWithClient(() async {
        await openHome(
          tester,
          server,
          size: size,
          home: const TripScheduleDetailScreen(
            tripId: profileTrip,
            scheduleId: 'visit-1',
          ),
        );
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(TripScheduleDetailScreen)),
          listen: false,
        );
        if (scenario == '열기 전 변경') {
          final city = globalItineraryControllerProvider(profileTrip);
          scope.read(city);
          await tester.pumpAndSettle();
          expect(scope.read(city).schedules.last.localStartTime, '09:30:00');
          row['local_start_time'] = '10:20:00';
          await scope.read(currentUserTripWorkspaceProvider(profileTrip).notifier)
              .refreshSections({WorkspaceSection.schedules});
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byIcon(Icons.edit_rounded));
        await tester.pumpAndSettle();
        server.failStops = scenario == '구간 조회 실패';
        final expected = scenario == '열기 전 변경' ? '10:20' : '09:30';
        await tester.tap(find.text(expected).hitTestable());
        await tester.pumpAndSettle();
        final editor = find.byType(ScheduleContextEditor);
        if (server.failStops) {
          expect(server.writes, isEmpty);
          expect(find.textContaining('저장하지 못했어요'), findsNothing);
          server.failStops = false;
          await tester.tap(find.textContaining('다시 시도').hitTestable());
          await tester.pumpAndSettle();
          expect(editor, findsOneWidget);
          return;
        }
        final fields = find.descendant(of: editor, matching: find.byType(TextField));
        expect(tester.widget<TextField>(fields.at(1)).controller!.text, expected);
        if (scenario == '종료 추가') {
          await tester.enterText(fields.at(2), '2026-12-28');
        }
        await tester.enterText(fields.at(3), '13:00');
        if (scenario == '입력 중 변경') row['local_start_time'] = '10:20:00';
        final save = find.text('변경 저장');
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        if (scenario == '입력 중 변경') {
          expect(server.writes, isEmpty);
          expect(row['local_start_time'], '10:20:00');
          await tester.tap(find.textContaining('다시 불러오기').hitTestable());
          await tester.pumpAndSettle();
          expect(tester.widget<TextField>(fields.at(1)).controller!.text, '10:20');
        } else {
          final sent = server.writes.single;
          expect(sent['p_local_start_time'], '$expected:00');
          expect(sent['p_local_end_time'], '13:00');
          expect(sent['p_end_timezone'], 'Asia/Tokyo');
          expect(DateTime.parse(sent['p_end_at'] as String), DateTime.utc(2026, 12, 28, 4));
        }
      }, () => server);
    });
  }

  test('구간을 바꾸면 다른 도시의 비어 있는 시간대를 출발 도시 값으로 채우지 않는다', () {
    final schedule = GlobalSchedule.fromJson({
      ...visit(1, '09:30', '아침 산책'),
      'stop_id': 'tokyo',
    });
    final args = ScheduleContextEditorArgs(
      schedule: schedule,
      confirmingWishlist: false,
      stops: [
        for (final id in ['tokyo', 'zurich'])
          TripStop.fromJson({
            'id': id,
            'trip_id': profileTrip,
            'destination_id': id,
            'position': 1,
            'visit_kind': 'planned',
            'created_at': stamp,
            'updated_at': stamp,
          }),
      ],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = scheduleContextEditorControllerProvider(args);
    final editor = container.read(provider.notifier);
    expect(editor.submit()?.timezone, 'Asia/Tokyo');
    editor.selectStop('zurich');
    expect(editor.submit(), isNull);
    expect(container.read(provider).validation, isNotNull);
  });
  for (final city in [false, true]) {
    testWidgets('현지 시간: ${city ? '도시별' : '날짜별'} 일정에서 분까지만 표시한다', (tester) async {
      final server = (await tester.runAsync(() async => _Server()))!;
      addTearDown(server.dispose);
      await http.runWithClient(() async {
        await openHome(tester, server, size: size);
        await tester.tap(find.descendant(
          of: find.byType(WorkspaceTabBar),
          matching: find.text('일정'),
        ));
        await tester.pumpAndSettle();
        if (city) {
          await tester.tap(find.text('도시별'));
          await tester.pumpAndSettle();
        }
        expect(find.textContaining('09:30'), findsWidgets);
        expect(find.textContaining('09:30:00'), findsNothing);
        expect(server.writes, isEmpty);
      }, () => server);
    });
  }

  testWidgets('현지 시간: 상세 시계를 누르면 같은 일정의 도시별 편집기에서 저장한다', (tester) async {
    final server = (await tester.runAsync(() async => _Server()))!;
    addTearDown(server.dispose);
    await http.runWithClient(() async {
      await openHome(
        tester,
        server,
        size: size,
        home: const TripScheduleDetailScreen(
          tripId: profileTrip,
          scheduleId: 'visit-1',
        ),
      );
      expect(find.text('09:30'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('09:30').hitTestable());
      await tester.pumpAndSettle();
      final editor = find.byType(ScheduleContextEditor);
      expect(editor, findsOneWidget);
      expect(tester.widget<ScheduleContextEditor>(editor).schedule.id, 'visit-1');
      expect(find.textContaining('09:30:00'), findsNothing);
      final start = find.descendant(of: editor, matching: find.text('09:30'));
      expect(find.descendant(of: editor, matching: find.text('12:15')), findsOneWidget);
      expect(server.writes, isEmpty);
      await tester.enterText(start, '11:15');
      final save = find.text('변경 저장');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      final write = server.writes.single;
      expect(write['p_schedule_id'], 'visit-1');
      expect(write['p_trip_id'], profileTrip);
      expect(write['p_stop_id'], 'stop');
      expect(write['p_local_start_date'], '2026-12-28');
      expect(write['p_local_start_time'], '11:15');
      expect(write['p_timezone'], 'Asia/Tokyo');
      expect(write['p_local_end_time'], '12:15:37.123');
      expect(DateTime.parse(write['p_start_at'] as String), DateTime.utc(2026, 12, 28, 2, 15));
      expect(editor, findsNothing);
      expect(find.text('11:15').hitTestable(), findsOneWidget);
    }, () => server);
  });

  testWidgets('현지 시간: 저장 거절은 편집기 안에 알리고 입력한 시간으로 재시도한다', (tester) async {
    final server = (await tester.runAsync(() async => _Server()))!;
    addTearDown(server.dispose);
    await http.runWithClient(() async {
      await openHome(
        tester,
        server,
        size: size,
        home: const TripScheduleDetailScreen(
          tripId: profileTrip,
          scheduleId: 'visit-1',
        ),
      );
      await tester.tap(find.byIcon(Icons.edit_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('09:30').hitTestable());
      await tester.pumpAndSettle();
      final editor = find.byType(ScheduleContextEditor);
      final start = find.descendant(of: editor, matching: find.text('09:30'));
      await tester.enterText(start, '10:45');
      server.refuse = true;
      final save = find.text('변경 저장');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.textContaining('저장하지 못했어요').hitTestable(), findsOneWidget);
      expect(server.writes, hasLength(1));
      server.refuse = false;
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(server.writes, hasLength(2));
      expect(server.writes.last['p_local_start_time'], '10:45');
      expect(editor, findsNothing);
    }, () => server);
  });
}

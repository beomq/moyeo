import 'dart:async';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_type_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import '../../tool/profile_support/fixture.dart';
import '../support/golden_fonts.dart';
import 'touch_size_fixture.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'route_swipe_fixture.dart';

Future<void> _frames(WidgetTester t, [int steps = 30]) async {
  for (var i = 0; i < steps; i++) {
    await t.pump(const Duration(milliseconds: 25));
  }
  expect(t.takeException(), isNull);
}

ModalRoute<Object?> _top(WidgetTester t) {
  late Route<Object?> top;
  t.state<NavigatorState>(find.byType(Navigator).last).popUntil((route) {
    top = route;
    return true;
  });
  return top as ModalRoute<Object?>;
}

Future<TestGesture> _drag(WidgetTester t, double to, {int steps = 15}) async {
  final width = t.view.physicalSize.width;
  final finger = await t.startGesture(
    Offset(5, t.view.physicalSize.height * .45),
  );
  for (var i = 0; i < steps; i++) {
    await finger.moveBy(
      Offset(width * to / steps, 0),
      timeStamp: Duration(milliseconds: 16 * i),
    );
    await t.pump(const Duration(milliseconds: 16));
  }
  return finger;
}

void main() {
  setUpAll(loadGoldenFonts);
  const trip = '/trips/$profileTrip';
  const paths = [
    '/notifications',
    '/profile',
    '/invite/abcdefghijklmnopqrstuvwx',
    '/global-trips/new',
    '/visits',
    '/visits/new',
    '/visits/new/quick',
    '/visits/new/detailed',
    '/visits/quick/organize',
    '/visits/quick/city-1',
    '/visits/quick/city-1/date',
    '/visits/edit/journey-1',
    '/visits/map',
    '/visits/country/JP',
    '/visits/share',
    '$trip/route',
    '$trip/itinerary',
    '$trip/attendance',
    '$trip/visits/import',
    '$trip/schedule/add?day=2026-12-28',
    '$trip/schedule/reorder?startDate=2026-12-27&endDate=2026-12-29',
    '$trip/schedule/visit-1',
    '$trip/expense/add',
    '$trip/expense/00000000-0000-4000-8000-000000000005',
    '$trip/expense/00000000-0000-4000-8000-000000000005/edit',
  ];
  test('새 화면도 가장자리 검사에 포함한다', () {
    final router = swipeRouter();
    Iterable<GoRoute> pages(List<RouteBase> routes) sync* {
      for (final route in routes) {
        if (route is GoRoute) yield route;
        yield* pages(route.routes);
      }
    }

    final covered = {
      for (final path in [trip, ...paths])
        router.configuration.findMatch(Uri.parse(path)).last.route,
    };
    const anchors = {
      '/',
      '/login',
      '/trips',
      '/invite',
      '/trips/invite/:token',
    };
    expect(
      pages(
        router.configuration.routes,
      ).where((route) => !anchors.contains(route.path)).toSet(),
      covered,
    );
  });
  for (final path in [trip, ...paths]) {
    final changed =
        path.startsWith('$trip/schedule/') || path.startsWith('$trip/expense/');
    for (final android in [false, if (changed) true]) {
      testWidgets('${android ? 'Android' : 'iOS'} $path', (t) async {
        await onRoute(
          t,
          android: android,
          path: path,
          body: (router, server) async {
            await _frames(t);
            final inTrip = path.startsWith('$trip/');
            final expense = path.contains('/expense/');
            if (inTrip) {
              unawaited(router.push(trip));
              await _frames(t);
              await t.tap(
                find.descendant(
                  of: find.byType(WorkspaceTabBar),
                  matching: find.text(expense ? '경비' : '일정'),
                ),
              );
              await _frames(t);
            }
            if (path.contains('/schedule/add') && !android) {
              final dates =
                  find
                      .descendant(
                        of: find.byType(ScheduleDateSelector),
                        matching: find.byType(Scrollable),
                      )
                      .first;
              final position = t.state<ScrollableState>(dates).position;
              final before = position.pixels;
              await t.drag(dates, Offset(before > 0 ? 130 : -130, 0));
              await _frames(t);
              expect(position.pixels, isNot(before));
            }
            final previous = _top(t);
            unawaited(
              router.push(
                path,
                extra:
                    path.startsWith('/visits/quick/city-1')
                        ? PersonalQuickCityVisit(
                          cityId: 'city-1',
                          countryIso2: 'IT',
                          cityName: '밀라노',
                          timezone: 'Europe/Rome',
                          undatedVisitCount: 1,
                          createdAt: DateTime(2026),
                          updatedAt: DateTime(2026),
                        )
                        : null,
              ),
            );
            await _frames(t);
            final route = _top(t);
            expect(route, isNot(same(previous)));
            final form =
                Uri.parse(path).path.endsWith('/add') || path.endsWith('/edit');
            if (form) {
              final field = find.byType(TextField).first;
              await t.ensureVisible(field);
              await t.enterText(field, '남길 글');
              await _frames(t);
            }
            if (form && expense) {
              final choice = find.byKey(const ValueKey('expense-type-common'));
              await t.ensureVisible(choice);
              await _frames(t);
              await t.tap(choice);
              await _frames(t);
            } else if (form) {
              final dropdown =
                  find.byType(CustomDropdownFormField<String>).first;
              await t.ensureVisible(dropdown);
              await _frames(t);
              await t.tap(dropdown);
              await _frames(t);
              await t.tap(find.text('카페').hitTestable().last);
              await _frames(t);
            }
            if (path.contains('/schedule/reorder') && !android) {
              await _reorderDuringSave(t, server, route);
            }
            if (path == '/visits/map') await _panMap(t, route);
            final lists =
                t
                    .stateList<ScrollableState>(find.byType(Scrollable))
                    .where(
                      (s) =>
                          s.position.axis == Axis.vertical &&
                          s.position.hasContentDimensions &&
                          s.position.maxScrollExtent > 60 &&
                          ModalRoute.of(s.context) == route,
                    )
                    .toList();
            if (lists.isNotEmpty) {
              lists.first.position.jumpTo(50);
              await _frames(t);
            }
            if (android) {
              expect(await router.routerDelegate.popRoute(), isTrue);
              await _frames(t);
            } else {
              final finger = await _drag(t, .3);
              final follows = route.animation!.value;
              await finger.moveBy(
                const Offset(-105, 0),
                timeStamp: const Duration(milliseconds: 900),
              );
              await finger.up(timeStamp: const Duration(milliseconds: 1200));
              await _frames(t);
              expect(_top(t), same(route));
              if (form) expect(find.text('남길 글'), findsOneWidget);
              if (lists.isNotEmpty) expect(lists.first.position.pixels, 50);
              if (form && expense) {
                expect(
                  t
                      .widget<ExpenseTypeSelector>(
                        find.byType(ExpenseTypeSelector),
                      )
                      .selectedType,
                  'common',
                );
              }
              if (form && !expense) {
                expect(
                  t
                      .widget<CustomDropdownFormField<String>>(
                        find.byType(CustomDropdownFormField<String>).first,
                      )
                      .value,
                  'cafe',
                );
              }
              final whole = await _drag(t, .7);
              await whole.up();
              await _frames(t);
              expect(follows, inExclusiveRange(0, 1));
            }
            expect(_top(t), same(previous));
            if (inTrip) {
              expect(
                t
                    .widget<WorkspaceTabBar>(find.byType(WorkspaceTabBar))
                    .selectedIndex,
                expense ? 2 : 1,
              );
            }
          },
        );
      });
    }
  }
}

Future<void> _reorderDuringSave(
  WidgetTester t,
  TouchServer server,
  ModalRoute<Object?> route,
) async {
  final gate = Completer<void>();
  server.holdWrite = gate;
  final finger = await t.startGesture(
    t.getCenter(find.byIcon(Icons.drag_handle).at(1)),
  );
  for (var i = 0; i < 8; i++) {
    await finger.moveBy(const Offset(0, 12));
    await t.pump(const Duration(milliseconds: 50));
  }
  await finger.up();
  await _frames(t);
  expect(server.writes, ['move_trip_schedule']);
  expect(find.text('저장 중'), findsOneWidget);
  final edge = await _drag(t, .7);
  await edge.up();
  await _frames(t);
  expect(_top(t), same(route));
  expect(route.animation!.value, 1);
  gate.complete();
  await _frames(t);
  expect(find.text('저장 중'), findsNothing);
  expect(find.textContaining('일정 이동을 저장하지 못했어요'), findsNothing);
}

Future<void> _panMap(WidgetTester t, ModalRoute<Object?> route) async {
  final map = find.byType(InteractiveViewer);
  expect(map, findsOneWidget);
  final controller = t.widget<InteractiveViewer>(map).transformationController!;
  controller.value = Matrix4.diagonal3Values(2, 2, 1);
  await t.pump();
  final finger = await t.startGesture(t.getCenter(map));
  for (var i = 0; i < 10; i++) {
    await finger.moveBy(const Offset(-10, 0));
    await t.pump(const Duration(milliseconds: 16));
  }
  await finger.up();
  await _frames(t);
  expect(controller.value.getTranslation().x, lessThan(0));
  expect(_top(t), same(route));
}

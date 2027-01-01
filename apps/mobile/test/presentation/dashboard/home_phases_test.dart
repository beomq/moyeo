import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import '../../support/golden_fonts.dart';
import 'home_phase_fixture.dart';

const _titles = ['출발 준비', '다음 일정', '오늘 다녀온 곳', '여행을 마쳤어요', '오늘의 일정 리스트'];

final _summary = find.byType(DashboardSummaryCards);
final _members = find.byType(DashboardDdayHeader);

/// 홈에 나온 카드 제목. 한 시기에는 하나만 보여야 한다.
List<String> _shownTitles() => [
  for (final title in _titles)
    if (find.text(title).evaluate().isNotEmpty) title,
];

/// 여러 줄로 나뉘었어도 [label]을 그대로 쓴 글.
Finder _text(String label) => find.byWidgetPredicate(
  (widget) => widget is Text && widget.data?.replaceAll('\n', ' ') == label,
);

Finder _press(String label) =>
    find.ancestor(of: _text(label), matching: find.byType(InkWell)).first;

int _selectedTab(WidgetTester tester) =>
    tester.widget<WorkspaceTabBar>(find.byType(WorkspaceTabBar)).selectedIndex;

double _top(WidgetTester tester, Finder finder) => tester.getTopLeft(finder).dy;

/// [names] 가운데 홈에 나온 것을 위에서부터.
List<String> _shownInOrder(WidgetTester tester, List<String> names) => [
  for (final name in names)
    if (_text(name).evaluate().isNotEmpty) name,
]..sort((a, b) => _top(tester, _text(a)).compareTo(_top(tester, _text(b))));

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(_text(label));
  await tester.pumpAndSettle();
  await tester.tap(_text(label));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGoldenFonts);

  homeTest('총무 표시를 유지하고 편집자와 조회자를 구분한다', (tester, server) async {
    await openHome(tester, server, size: const Size(390, 844));
    await tester.ensureVisible(_members);
    await tester.pumpAndSettle();

    final wallet = find.descendant(
      of: _members,
      matching: find.byIcon(Icons.wallet_rounded),
    );
    final marker = tester.widget<DecoratedBox>(
      find.ancestor(of: wallet, matching: find.byType(DecoratedBox)).first,
    );
    final fill = (marker.decoration as BoxDecoration).color!;
    final ink = tester.widget<Icon>(wallet).color!;
    final a = ink.computeLuminance() + .05;
    final b = fill.computeLuminance() + .05;
    expect(a > b ? a / b : b / a, greaterThanOrEqualTo(3));

    for (final (name, role) in [('하늘', '총무'), ('바다', '메이트'), ('유리', '게스트')]) {
      final badge = find.descendant(of: _members, matching: find.text(role));
      final member = find.descendant(of: _members, matching: find.text(name));
      expect(
        tester.getCenter(badge).dx,
        closeTo(tester.getCenter(member).dx, 1),
      );
    }
  });

  group('배지와 홈, 지도 기록이 같은 시기를 말한다', () {
    for (final (now, badge, title, ended) in [
      (tokyo(26, 23, 59), 'D-1', '출발 준비', false),
      (tokyo(27, 9), '여행 중', '다음 일정', false),
      (tokyo(29, 23, 50), '여행 중', '다음 일정', false),
      (tokyo(30, 9), '여행 종료', '여행을 마쳤어요', true),
    ]) {
      homeTest('$badge, ${now.day}일', (tester, server) async {
        server.now = now;
        server.schedules = [
          visit(1, '12:00', '첫날 점심', day: '2026-12-27'),
          visit(2, '23:55', '마지막 야경', day: '2026-12-29'),
        ];
        await openHome(tester, server);

        expect(find.text(badge), findsOneWidget);
        expect(_shownTitles(), [title]);
        expect(find.text('내 여행 지도에 기록'), ended ? findsOneWidget : findsNothing);
      });
    }

    homeTest('화면을 켜 둔 채 자정이 지나면 배지와 홈이 함께 바뀐다', (tester, server) async {
      server
        ..now = DateTime(2026, 12, 26, 23, 59, 30)
        ..schedules = [visit(1, null, '첫날 산책', day: '2026-12-27', zone: null)];
      await openHome(tester, server);
      expect(find.text('D-1'), findsOneWidget);

      server.now = DateTime(2026, 12, 27);
      await tester.pump(const Duration(seconds: 30));

      expect(find.text('여행 중'), findsOneWidget);
      expect(_shownTitles(), ['다음 일정']);
    });

    // 그곳이 먼저 27일이 되어도, 아직 26일이어도 집의 자정에 떠나는 날이 된다.
    for (final (phone, place, midnight) in [
      ('UTC', 'Asia/Tokyo', DateTime.utc(2026, 12, 27)),
      ('America/New_York', 'Asia/Tokyo', DateTime.utc(2026, 12, 27, 5)),
      ('Asia/Seoul', 'America/New_York', DateTime.utc(2026, 12, 26, 15)),
    ]) {
      homeTest('떠나는 날은 휴대폰의 자정에 시작한다: $phone에서 $place', (tester, server) async {
        server
          ..cities = [(place, '2026-12-27', '2026-12-29')]
          ..now = ZonedScheduleTime.atLocation(
            midnight.subtract(const Duration(seconds: 30)),
            phone,
          )
          ..schedules = [
            visit(1, null, '첫날 산책', day: '2026-12-27', zone: null),
          ];
        await openHome(tester, server);
        expect(find.text('D-1'), findsOneWidget);
        expect(_shownTitles(), ['출발 준비']);

        server.now = ZonedScheduleTime.atLocation(midnight, phone);
        await tester.pump(const Duration(seconds: 30));
        expect(find.text('여행 중'), findsOneWidget);
        expect(_shownTitles(), ['다음 일정']);
      });
    }

    for (final (start, end) in [
      ('not-a-date', '2026-12-20'),
      ('2026-12-20', ''),
    ]) {
      homeTest('날짜를 읽지 못하면 지금 홈을 그대로 둔다: $start~$end', (tester, server) async {
        server
          ..start = start
          ..end = end;
        await openHome(tester, server);

        expect(_shownTitles(), ['오늘의 일정 리스트']);
        expect(find.textContaining('18:30'), findsOneWidget);
        expect(find.text('내 여행 지도에 기록'), findsNothing);
        expect(_top(tester, _summary), lessThan(_top(tester, _members)));
        expect(
          _top(tester, _members),
          lessThan(_top(tester, find.text('오늘의 일정 리스트'))),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('여행 전', () {
    for (final (now, days, date) in [
      (tokyo(26, 9), '하루 남았어요', '내일 떠나요'),
      (tokyo(25, 9), '이틀 남았어요', '12월 27일에 떠나요'),
      (tokyo(15, 9), '12일 남았어요', '12월 27일에 떠나요'),
    ]) {
      homeTest(days, (tester, server) async {
        server.now = now;
        await openHome(tester, server);

        expect(find.text(days), findsOneWidget);
        expect(find.text(date), findsOneWidget);
      });
    }

    final planned = [
      visit(1, '09:30', '첫날', day: '2026-12-27'),
      visit(2, '09:30', '둘째 날', day: '2026-12-28'),
      visit(3, '09:30', '셋째 날', day: '2026-12-29'),
    ];
    for (final (name, visits, text) in [
      ('일정 0개', <Map<String, Object?>>[], '아직 일정이 없어요'),
      (
        '가고 싶은 곳은 일정으로 세지 않는다',
        [visit(1, null, '전망대', status: 'wishlist')],
        '아직 일정이 없어요',
      ),
      ('이틀이 빈 5개', fiveVisits, '일정 5곳, 이틀은 비어 있어요'),
      ('하루가 빈 2개', planned.take(2).toList(), '일정 2곳, 하루는 비어 있어요'),
      (
        '여행 밖의 날짜만 있는 1개',
        [visit(1, null, '짐 싸기', day: '2026-12-26')],
        '일정 1곳, 3일은 비어 있어요',
      ),
      ('빈 날 없는 3개', planned, '일정 3곳 보기'),
    ]) {
      homeTest('$name: $text', (tester, server) async {
        server
          ..now = tokyo(15, 9)
          ..schedules = visits;
        await openHome(tester, server);

        await _tap(tester, text);

        expect(_selectedTab(tester), 1);
      });
    }

    homeTest('일 년이 넘는 여행도 빈 날을 끝까지 센다', (tester, server) async {
      server
        ..now = tokyo(15, 9)
        ..start = '2027-01-01'
        ..end = '2028-01-02'
        ..schedules = [visit(1, '09:30', '첫날', day: '2027-01-01')];
      await openHome(tester, server);

      expect(_text('일정 1곳, 366일은 비어 있어요'), findsOneWidget);
    });
  });

  group('여행 중', () {
    homeTest('다음에 갈 곳을 크게, 그 뒤에 갈 곳을 한 줄씩 보여 준다', (tester, server) async {
      await openHome(tester, server);

      expect(_shownTitles(), ['다음 일정']);
      expect(find.text('2일 차'), findsOneWidget);
      // 휴대폰도 도쿄에 있어 어느 시각인지 말할 것이 없다.
      expect(find.textContaining('Asia/'), findsNothing);
      expect(find.textContaining('현지 시각'), findsNothing);
      expect(find.text('아메요코 시장'), findsNothing);
      expect(
        tester.getSize(find.text('18:30')).height,
        greaterThan(tester.getSize(find.text('20:00')).height),
      );
      expect(
        _top(tester, find.text('시부야 스카이 전망대')),
        lessThan(_top(tester, find.text('저녁 이자카야'))),
      );
      expect(
        _top(tester, _summary),
        lessThan(_top(tester, find.text('다음 일정'))),
      );
      expect(
        _top(tester, find.text('저녁 이자카야')),
        lessThan(_top(tester, _members)),
      );
    });

    homeTest('늦게 넣은 일정도 먼저 시작하면 앞에 온다', (tester, server) async {
      const names = ['저녁 식사', '점심 식사'];
      server
        ..now = tokyo(28, 11)
        ..schedules = [
          visit(1, '20:00', names[0]),
          visit(2, '12:00', names[1]),
        ];
      await openHome(tester, server);
      expect(_shownInOrder(tester, names), ['점심 식사', '저녁 식사']);

      await _tap(tester, '오늘 일정 2개 자세히 보기');
      expect(_shownInOrder(tester, names), names, reason: '펼치면 앱의 순서');

      await _tap(tester, '오늘 일정 접기');
      server.now = tokyo(28, 20);
      await tester.pump(const Duration(hours: 9));
      expect(_shownTitles(), ['오늘 다녀온 곳']);
      expect(_shownInOrder(tester, names), ['점심 식사', '저녁 식사']);
    });

    homeTest('시각이 없는 곳은 시각이 있는 곳 뒤에 앱의 순서로 온다', (tester, server) async {
      const names = ['편의점', '선물 가게', '점심 식사'];
      server
        ..now = tokyo(28, 11, 59)
        ..schedules = [
          visit(1, null, names[0]),
          visit(2, null, names[1]),
          visit(3, '12:00', names[2]),
        ];
      await openHome(tester, server);
      expect(_shownInOrder(tester, names), ['점심 식사', '편의점', '선물 가게']);

      server.now = tokyo(28, 12);
      await tester.pump(const Duration(minutes: 1));
      expect(_shownTitles(), ['다음 일정']);
      expect(_shownInOrder(tester, names), ['편의점', '선물 가게']);
    });

    homeTest('시간대가 섞여도 실제로 먼저 시작하는 곳이 앞에 온다', (tester, server) async {
      // 로스앤젤레스의 02:00은 도쿄의 19:00이다.
      const names = ['공항 도착', '전망대'];
      server.schedules = [
        visit(1, '02:00', names[0], zone: 'America/Los_Angeles'),
        visit(2, '18:30', names[1]),
      ];
      await openHome(tester, server);

      expect(_shownInOrder(tester, names), ['전망대', '공항 도착']);
    });

    homeTest('다섯 곳을 넘어도 늦게 넣은 이른 일정이 보이고 가장 늦은 곳을 접는다', (tester, server) async {
      final names = [
        for (var hour = 14; hour < 19; hour++) '$hour시 장소',
        '점심 식사',
      ];
      server
        ..now = tokyo(28, 11)
        ..schedules = [
          for (var i = 0; i < 5; i++) visit(i + 1, '${14 + i}:00', names[i]),
          visit(6, '12:00', '점심 식사'),
        ];
      await openHome(tester, server);

      expect(_shownInOrder(tester, names), ['점심 식사', ...names.take(4)]);
    });

    homeTest('같은 때 시작하면 앱의 순서를 따른다', (tester, server) async {
      const names = ['나중 이름', '가장 이름'];
      server.schedules = [
        visit(1, '18:30', names[0]),
        visit(2, '18:30', names[1]),
      ];
      await openHome(tester, server);

      expect(_shownInOrder(tester, names), names);
    });

    homeTest('지났는지는 일정에 적힌 시간대로 본다', (tester, server) async {
      // 도쿄 17시는 로스앤젤레스의 같은 날 0시다.
      server.schedules = [
        visit(1, '16:00', '도쿄 카페'),
        visit(2, '01:00', '공항 도착', zone: 'America/Los_Angeles'),
      ];
      await openHome(tester, server);

      expect(_shownTitles(), ['다음 일정']);
      expect(find.text('공항 도착'), findsOneWidget);
      expect(find.text('도쿄 카페'), findsNothing);
    });

    homeTest('켜 둔 화면은 시작하는 순간 다음 곳으로 바뀌고 새로 불러오지 않는다', (tester, server) async {
      server.now = tokyo(28, 18, 29, 30);
      await openHome(tester, server);
      final requests = Map.of(server.calls);

      server.now = tokyo(28, 18, 29, 59);
      await tester.pump(const Duration(seconds: 29));
      expect(find.text('시부야 스카이 전망대'), findsOneWidget);

      server.now = tokyo(28, 18, 30);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('시부야 스카이 전망대'), findsNothing);
      expect(find.text('저녁 이자카야'), findsOneWidget);

      server.now = tokyo(28, 20);
      await tester.pump(const Duration(minutes: 90));
      expect(_shownTitles(), ['오늘 다녀온 곳']);
      expect(server.calls, requests);
    });

    homeTest('일정에 적힌 시간대의 자정이 지나면 그 일정이 오늘로 들어온다', (tester, server) async {
      server
        ..now = tokyo(28, 16, 59, 30)
        ..schedules = [visit(1, '05:00', '공항 도착', zone: 'America/Los_Angeles')];
      await openHome(tester, server);
      expect(_shownTitles(), ['오늘의 일정 리스트']);

      server.now = tokyo(28, 17);
      await tester.pump(const Duration(seconds: 30));

      expect(_shownTitles(), ['다음 일정']);
      expect(find.text('공항 도착'), findsOneWidget);
    });

    homeTest('앱으로 돌아오면 지금 시각으로 다시 본다', (tester, server) async {
      await openHome(tester, server);
      final requests = Map.of(server.calls);

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      server.now = tokyo(28, 19);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(find.text('시부야 스카이 전망대'), findsNothing);
      expect(find.text('저녁 이자카야'), findsOneWidget);
      expect(server.calls, requests);
    });

    homeTest('시각이 없는 곳은 지났다고 하지 않는다', (tester, server) async {
      server
        ..now = tokyo(28, 22)
        ..schedules = [visit(1, '09:30', '아침 식사'), visit(2, null, '편의점')];
      await openHome(tester, server);

      expect(_shownTitles(), ['다음 일정']);
      expect(find.text('시간 미정'), findsOneWidget);
      expect(find.text('편의점'), findsOneWidget);
      expect(find.text('아침 식사'), findsNothing);
    });

    homeTest('모두 지났으면 다음 곳을 지어내지 않고 다녀온 곳을 남긴다', (tester, server) async {
      server.now = tokyo(28, 21);
      await openHome(tester, server);

      expect(_shownTitles(), ['오늘 다녀온 곳']);
      expect(find.text('2일 차'), findsNothing);
      for (final row in fiveVisits) {
        expect(find.text(row['title']! as String), findsOneWidget);
      }
    });

    homeTest('오늘 일정이 없으면 지금 순서와 빈 안내를 그대로 둔다', (tester, server) async {
      server.now = tokyo(27, 9);
      await openHome(tester, server);

      expect(_shownTitles(), ['오늘의 일정 리스트']);
      expect(find.text('오늘 등록된 일정이 없어요.'), findsOneWidget);
      expect(
        _top(tester, _members),
        lessThan(_top(tester, find.text('오늘의 일정 리스트'))),
      );
      await _tap(tester, '전체보기');
      expect(_selectedTab(tester), 1);
    });

    for (final (where, zone) in [
      ('파리에 있는 사람', 'Europe/Paris'),
      ('서울에 있는 친구', 'Asia/Seoul'),
    ]) {
      final there = zone == 'Europe/Paris';
      homeTest('$where에게도 파리의 다음 일정은 같다', (tester, server) async {
        server
          ..cities = [('Europe/Paris', '2026-12-27', '2026-12-29')]
          // 파리 28일 17:30, 서울은 이미 29일 01:30이다.
          ..now = ZonedScheduleTime.atLocation(
            DateTime.utc(2026, 12, 28, 16, 30),
            zone,
          )
          ..schedules = [
            typedVisit(1, '2026-12-28', '10:00', '루브르 박물관'),
            typedVisit(2, '2026-12-28', '19:00', '에펠탑 야경'),
            typedVisit(3, '2026-12-29', '01:00', '다음 날'),
          ];
        await openHome(tester, server);

        expect(find.text('여행 중'), findsOneWidget);
        expect(find.text('19:00'), findsOneWidget);
        expect(_text('에펠탑 야경'), findsOneWidget);
        expect(find.text('2일 차'), findsOneWidget);
        final note = find.text('현지 시각');
        expect(note, there ? findsNothing : findsOneWidget);

        await _tap(tester, '전체보기');
        expect(_text('루브르 박물관'), findsOneWidget);
        expect(_text('다음 날'), findsNothing);
        expect(
          _text('시각은 현지 시각이에요.'),
          there ? findsNothing : findsOneWidget,
        );
      });
    }

    homeTest('켜 둔 화면은 그곳의 자정에 여행이 끝난 것을 안다', (tester, server) async {
      // 서울 30일 07:59:30은 파리 29일 23:59:30이다.
      DateTime seoul(int second) => ZonedScheduleTime.atLocation(
        DateTime.utc(2026, 12, 29, 22, 59, second),
        'Asia/Seoul',
      );
      server
        ..cities = [('Europe/Paris', '2026-12-27', '2026-12-29')]
        ..now = seoul(30)
        ..schedules = [];
      await openHome(tester, server);
      expect(find.text('여행 중'), findsOneWidget);

      server.now = seoul(60);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('여행 종료'), findsOneWidget);
    });

    homeTest('도시를 옮기는 날 저녁 일정은 도착한 도시의 시계로 남는다', (tester, server) async {
      server
        ..end = '2026-12-31'
        ..cities = [
          ('Europe/Paris', '2026-12-27', '2026-12-29'),
          ('America/New_York', '2026-12-29', '2026-12-31'),
        ]
        ..now = ZonedScheduleTime.atLocation(
          DateTime.utc(2026, 12, 29, 23),
          'America/New_York',
        )
        ..schedules = [
          typedVisit(1, '2026-12-29', '09:00', '파리 아침'),
          typedVisit(2, '2026-12-29', '20:00', '뉴욕 저녁'),
        ];
      await openHome(tester, server);

      expect(_shownTitles(), ['다음 일정']);
      expect(_text('뉴욕 저녁'), findsOneWidget);
      expect(_text('파리 아침'), findsNothing);
      expect(find.text('현지 시각'), findsNothing);
    });

    homeTest('자세히 보기는 지금 쓰는 줄을 펼치고 다시 접는다', (tester, server) async {
      await openHome(tester, server);

      await _tap(tester, '오늘 일정 5개 자세히 보기');
      for (final row in [
        '2일 차 • 09:30',
        '아침 식사 (카페)',
        '2일 차 • 15:30',
        '2일 차 • 20:00',
      ]) {
        expect(find.text(row), findsOneWidget);
      }
      expect(find.textContaining('Asia/'), findsNothing);
      expect(_selectedTab(tester), 0);

      await _tap(tester, '오늘 일정 접기');
      expect(find.text('2일 차 • 09:30'), findsNothing);
      expect(_shownTitles(), ['다음 일정']);
    });

    for (final (count, label) in [
      (1, '오늘 일정 자세히 보기'),
      (2, '오늘 일정 2개 자세히 보기'),
      (6, '오늘 일정 6개 자세히 보기'),
    ]) {
      homeTest('$count곳: $label', (tester, server) async {
        server
          ..now = tokyo(28, 8)
          ..schedules = [
            for (var i = 1; i <= count; i++) visit(i, '1$i:00', '$i번째 장소'),
          ];
        await openHome(tester, server);
        expect(find.textContaining('번째 장소'), findsNWidgets(count.clamp(1, 5)));

        await _tap(tester, label);
        expect(find.textContaining('2일 차 • '), findsNWidgets(count));
        await _tap(tester, '전체보기');
        expect(_selectedTab(tester), 1);
      });
    }
  });

  group('여행 후', () {
    homeTest('사진만 한 번 읽고, 정산은 그 탭을 열 때 읽는다', (tester, server) async {
      server.now = tokyo(30, 9);
      await openHome(tester, server);
      expect(_shownTitles(), ['여행을 마쳤어요']);
      for (final name in ['trip_settlement_snapshot', 'trip_expense_page']) {
        expect(server.calls, isNot(contains('rpc/$name')));
      }
      expect(server.calls['photos'], 1);

      await _tap(tester, '남은 정산 확인하기');

      expect(_selectedTab(tester), 2);

      await _tap(tester, '사진');

      expect(_selectedTab(tester), 3);
      expect(server.calls['photos'], 1);
    });

    homeTest('다녀온 날과 곳을 차례로 보여 주고 사진이 없으면 모두 보기가 없다', (tester, server) async {
      server.now = tokyo(30, 9);
      await openHome(tester, server);
      expect(find.text('2일 차'), findsOneWidget);
      expect(find.textContaining('아침 식사, 우에노 공원, 아메요코 시장'), findsOneWidget);
      expect(find.textContaining('모두 보기'), findsNothing);
    });

    homeTest('일정이 없던 여행은 다녀왔다고 하지 않는다', (tester, server) async {
      server
        ..now = tokyo(30, 9)
        ..schedules = [];
      await openHome(tester, server);

      expect(_shownTitles(), ['여행을 마쳤어요']);
      expect(find.textContaining('일 차'), findsNothing);
    });
  });

  group('날씨와 환율의 자리', () {
    for (final (now, first) in [
      (tokyo(11, 9), false),
      (tokyo(12, 9), true),
      (tokyo(28, 17), true),
      (tokyo(30, 9), false),
    ]) {
      homeTest('12월 ${now.day}일: ${first ? '맨 위' : '맨 아래'}, 답이 와도 그대로', (
        tester,
        server,
      ) async {
        server
          ..now = now
          ..holdForecast = Completer<void>();
        await openHome(tester, server, settle: false);
        bool above() => _top(tester, _summary) < _top(tester, _members);
        expect(above(), first);

        server.holdForecast!.complete();
        await tester.pumpAndSettle();

        expect(above(), first);
      });
    }

    homeTest('여행 중에 날씨를 못 불러와도 맨 위에 둔다', (tester, server) async {
      server.forecastStatus = 500;
      await openHome(tester, server);

      expect(find.text('날씨 정보를 불러오지 못했어요.'), findsOneWidget);
      expect(
        _top(tester, _summary),
        lessThan(_top(tester, find.text('다음 일정'))),
      );
    });
  });

  homeTest('좁은 화면에서도 낱말 중간에서 줄이 바뀌지 않는다', (tester, server) async {
    server.now = tokyo(15, 9);
    await openHome(tester, server, size: const Size(320, 568), scale: 1.2);

    expect(find.text('12일\n남았어요'), findsOneWidget);
    expect(find.text('일정 5곳, 이틀은 비어\n있어요'), findsOneWidget);
  });

  final phases = [
    (tokyo(15, 9), '출발 준비', ['일정 5곳, 이틀은 비어 있어요']),
    (tokyo(28, 17), '다음 일정', ['전체보기', '오늘 일정 5개 자세히 보기']),
    (tokyo(30, 9), '여행을 마쳤어요', ['남은 정산 확인하기']),
  ];
  for (final (now, title, buttons) in phases) {
    homeTest('$title: 조회만 하는 사람에게는 초대와 공금 버튼이 없다', (tester, server) async {
      server
        ..now = now
        ..role = 'viewer';
      await openHome(tester, server);

      expect(_shownTitles(), [title]);
      expect(find.text('멤버 초대'), findsNothing);
      expect(find.text('공금 예산 현황 보기'), findsNothing);
    });

    homeTest('$title: 좁은 화면의 큰 글자에서도 누를 수 있고 잘리지 않는다', (tester, server) async {
      const long = '시부야 스카이 전망대에서 해 지는 모습 보고 기념사진 찍기';
      server
        ..now = now
        ..schedules = [
          ...fiveVisits.take(3),
          visit(4, '18:30', long),
          visit(5, null, '저녁 이자카야에서 다 같이 늦은 저녁 식사하기'),
        ];
      await openHome(tester, server, size: const Size(320, 568), scale: 1.2);

      for (final label in buttons) {
        expect(tester.getSize(_press(label)).height, greaterThanOrEqualTo(44));
        final node = tester.getSemantics(_press(label));
        expect(node.label, contains(label));
        expect(node, isSemantics(isButton: true, hasTapAction: true));
      }
      if (buttons.contains('오늘 일정 5개 자세히 보기')) {
        await _tap(tester, '오늘 일정 5개 자세히 보기');
        expect(_text(long), findsOneWidget);
      }
      final texts = find.descendant(
        of: find.byType(TripDashboardTab),
        matching: find.byType(RichText),
      );
      for (final element in texts.evaluate()) {
        final text = element.renderObject! as RenderParagraph;
        expect(
          text.didExceedMaxLines,
          isFalse,
          reason: text.text.toPlainText(),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/app/text_scale_policy.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/expenses/screens/settle_screen.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_batch_sheet.dart';

import '../../core/util/settlement_wire_test.dart' show Json, id;
import 'expense_mutation_fixture.dart';
import 'settlement_leavers_fixture.dart';

const _pending = 'no settlement yet, the debtor left';
const _partly = 'partly received, the debtor left';
const _finished = 'finished after the debtor left';
const _opened = 'new settlement without the one who left, open';
const _none = '앱에서는 더 묻지 않아요';

/// 남은 두 사람끼리만 나눈 미리보기. 저녁 둘에서 민수가 영희에게 100원, 영희가
/// 민수에게 200원을 갚아야 한다.
LeaverFixture _ready({int? as}) {
  final h = LeaverFixture(_pending, as: as);
  final owner = h.people.firstWhere((p) => p['role'] == 'owner')['id'];
  final other = h.people.firstWhere((p) => p['role'] != 'owner')['id'];
  Json line(Object? user, int paid, int owed) => {
    'user_id': user,
    'paid_minor': '$paid',
    'owed_minor': '$owed',
    'net_minor': '${paid - owed}',
  };
  h.preview = {
    'trip_id': journey,
    'base_currency': 'KRW',
    'exponent': 0,
    'expense_ids': [for (final b in h.bills) b['id']]..sort(),
    'expense_count': h.bills.length,
    'share_count': 4,
    'outstanding_minor': '300',
    'balances': [line(owner, 200, 100), line(other, 100, 200)],
    'left_open': h.book['start']['left_open'],
    'locks': [for (final b in h.bills) b['id']],
    'zero_net': false,
    'transfers': [
      {'from_user_id': other, 'to_user_id': owner, 'amount_minor': '100'},
    ],
  };
  return h;
}

enum _At { screen, records, tab }

void main() {
  setUpAll(() async {
    final font = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await font.load();
  });

  Future<LeaverFixture> show(
    WidgetTester tester,
    LeaverFixture Function() make, {
    _At at = _At.screen,
    Size size = const Size(390, 844),
    double scale = 1,
    bool dark = false,
  }) async {
    final h =
        (await tester.runAsync(() async {
          final fixture = make();
          await fixture.open();
          // 화면 없이 예약된 새로고침을 여기서 마친다.
          await Future<void>.delayed(Duration.zero);
          return fixture;
        }))!;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: h.box,
        child: MaterialApp(
          theme: dark ? darkTheme : lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                // 앱과 같은 한도까지만 커진다.
                child: Builder(
                  builder: (context) => applyAppTextScale(context, child!),
                ),
              ),
          home: switch (at) {
            _At.screen => SettleScreen(tripId: journey),
            _At.tab => Scaffold(
              body: TripExpensesTab(
                workspace: h.access.workspace,
                read: h.access.read,
              ),
            ),
            _At.records => Scaffold(
              body: Builder(
                builder:
                    (context) => TextButton(
                      onPressed:
                          () => showSettlementBatchSheet(
                            context,
                            tripId: journey,
                          ),
                      child: const Text('내역 열기'),
                    ),
              ),
            ),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (at == _At.records) {
      await tester.tap(find.text('내역 열기'));
      await tester.pumpAndSettle();
    }
    return h;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final button = find.text(text);
    await tester.scrollUntilVisible(
      button,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> yes(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(FilledButton, label));
    await tester.pumpAndSettle();
  }

  List<String> sharing(WidgetTester tester) {
    final shared = <String>[];
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      shared.add(call.arguments['text'] as String);
      return 'done';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return shared;
  }

  const tall = Size(390, 3000);

  for (final name in leaverStates) {
    for (final as in [0, 1]) {
      for (final at in _At.values) {
        testWidgets('실제 답을 막힌 것 없이 보여 준다: $name, $as번째 사람, ${at.name}', (
          tester,
        ) async {
          final h = await show(
            tester,
            () => LeaverFixture(name, as: as),
            at: at,
            size: tall,
          );
          for (final wrong in [
            '정산이 멈췄어요',
            '불러오지 못했어요',
            '불러오고 있어요',
            '확인이 필요한 경비',
            '확인해야 해요',
            '확인 필요',
            '다시 초대',
            '아직 정산할 수 없어요',
            '000000',
          ]) {
            expect(find.textContaining(wrong), findsNothing);
          }
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(h.writes, isEmpty);
        });
      }
    }
  }

  testWidgets('새 항목이 없는 지금의 서버에서는 하던 대로 보여 준다', (tester) async {
    await show(
      tester,
      () => LeaverFixture('control: open, everybody here', knows: false),
    );
    expect(find.text('이 글 보내기'), findsOneWidget);
    expect(find.text('여기서 마무리'), findsNothing);
    expect(find.text('정산 취소하기'), findsNothing);
    expect(find.text('따로 해결할 돈'), findsNothing);
  });

  testWidgets('새 항목이 없는 서버에서 누가 떠나면 정산할 수 없다고 말한다', (tester) async {
    await show(tester, () => LeaverFixture(_pending, knows: false));
    expect(find.text('이 여행은 아직 정산할 수 없어요'), findsOneWidget);
    expect(find.textContaining('다시 들어오기 전에는'), findsWidgets);
    expect(find.text('따로 해결할 돈'), findsNothing);
  });

  group('떠난 사람을 빼고 시작하기', () {
    testWidgets('누르기 전에 따로 해결할 돈을 보여 주고, 남은 사람끼리만 나눈다', (tester) async {
      final h = await show(tester, _ready, size: tall);
      expect(find.text('따로 해결할 돈'), findsOneWidget);
      expect(find.text('이전 멤버 → 민수'), findsOneWidget);
      expect(find.text('500원'), findsOneWidget);
      expect(find.text('이전 멤버 → 영희'), findsOneWidget);
      expect(find.text('400원'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('따로 해결할 돈')).dy,
        lessThan(tester.getTopLeft(find.text('이 금액으로 정산하기')).dy),
      );

      h.lose = true;
      await tap(tester, '이 금액으로 정산하기');
      expect(find.textContaining('따로 해결할 돈으로 적어 두고'), findsOneWidget);
      await yes(tester, '정산 시작');
      expect(find.textContaining('기록됐는지 확인하지 못했어요'), findsOneWidget);
      await tap(tester, '이 금액으로 정산하기');
      await yes(tester, '정산 시작');
      expect(h.writes, hasLength(2));
      expect(h.writes.last.$2, h.writes.first.$2);
      expect(h.applied, hasLength(1));
      expect(find.textContaining('영희 → 민수 100원'), findsOneWidget);
      expect(find.text('이전 멤버 → 민수'), findsOneWidget);
    });

    testWidgets('여행장이 아니면 볼 수만 있다', (tester) async {
      await show(tester, () => _ready(as: 1), size: tall);
      expect(find.text('따로 해결할 돈'), findsOneWidget);
      expect(find.text('정산은 여행장이 시작할 수 있어요.'), findsOneWidget);
      expect(find.text('이 금액으로 정산하기'), findsNothing);
    });

    for (final (what, spoil) in <(String, void Function(Json))>[
      (
        '이체가 사람별 금액과 1원 다르면',
        (p) => (p['transfers'] as List).single['amount_minor'] = '99',
      ),
      (
        '따로 해결할 돈이 화면과 다르면',
        (p) =>
            p['left_open'] = [
              {...(p['left_open'] as List).first as Json, 'amount_minor': '1'},
            ],
      ),
      (
        '모르는 사람에게 보내라고 하면',
        (p) => (p['transfers'] as List).single['to_user_id'] = writer,
      ),
      ('모르는 경비가 들어 있으면', (p) => p['expense_ids'] = [mealId, journey]),
    ]) {
      testWidgets('$what 시작하지 못한다', (tester) async {
        await show(tester, () {
          final h = _ready();
          spoil(h.preview!);
          return h;
        }, size: tall);
        expect(find.text('정산 내역을 불러오지 못했어요.'), findsOneWidget);
        expect(find.text('이 금액으로 정산하기'), findsNothing);
      });
    }

    testWidgets('계정을 지운 두 사람의 돈은 합치지 않고 두 줄로 적는다', (tester) async {
      await show(tester, () {
        final h = _ready();
        final to = h.viewer;
        final twice = [
          {'from_user_id': null, 'to_user_id': to, 'amount_minor': '500'},
          {'from_user_id': null, 'to_user_id': to, 'amount_minor': '500'},
        ];
        h.book['start']['left_open'] = twice;
        h.preview!['left_open'] = twice;
        return h;
      }, size: tall);
      expect(find.text('탈퇴한 멤버 → 민수'), findsNWidgets(2));
      expect(find.text('500원'), findsNWidgets(2));
      expect(find.text('1,000원'), findsNothing);
    });

    testWidgets('떠난 사람이 둘이면 서로 다른 사람인 것을 알 수 있다', (tester) async {
      await show(tester, () {
        final h = _ready();
        final two = [
          {
            'from_user_id': payer,
            'to_user_id': h.viewer,
            'amount_minor': '500',
          },
          {
            'from_user_id': debtor,
            'to_user_id': h.viewer,
            'amount_minor': '400',
          },
        ];
        h.book['start']['left_open'] = two;
        h.preview!['left_open'] = two;
        return h;
      }, size: tall);
      expect(find.text('이전 멤버 (1) → 민수'), findsOneWidget);
      expect(find.text('이전 멤버 (2) → 민수'), findsOneWidget);
    });

    testWidgets('남은 사람이 할 일이 있으면 누가 무엇을 할지만 말한다', (tester) async {
      await show(tester, () {
        final h = LeaverFixture(_pending);
        final other = h.people.firstWhere((p) => p['id'] != h.viewer)['id'];
        h.hasDraft = true;
        h.book['reasons'] = ['departed', 'draft'];
        h.book['start'] = {
          'ready': false,
          'blockers': ['draft'],
          'waiting_for': [
            {'user_id': other, 'expenses': 0, 'drafts': 1},
          ],
          'not_counted': <String>[],
          'left_open': h.book['start']['left_open'],
        };
        return h;
      }, size: tall);
      expect(find.text('환율을 정하지 않은 경비 1건'), findsOneWidget);
      expect(find.textContaining('적은 사람인 영희님이'), findsOneWidget);
      // 떠난 사람이 있는 경비라고 해서 막지는 않는다.
      expect(find.text('환율 대기'), findsNothing);
      expect(find.textContaining('여행을 떠나'), findsNothing);
      expect(find.text('이 금액으로 정산하기'), findsNothing);
    });

    testWidgets('누구를 기다리는지 아는 서버에서는 지우면 정산할 수 있다고 말한다', (tester) async {
      await show(tester, () {
        final h = LeaverFixture(_pending);
        final bill =
            h.bills.first..addAll({
              'created_by': h.viewer,
              'paid_by': h.viewer,
              'reasons': ['sum_mismatch'],
            });
        final shares =
            (bill['shares'] as List)..removeWhere(
              (s) => !h.people.any((p) => p['id'] == s['user_id']),
            );
        bill['expense_participants'] = [
          for (final p in bill['expense_participants'] as List)
            if (shares.any((s) => s['user_id'] == p['user_id'])) p,
        ];
        h.book['start'] = {
          'ready': false,
          'blockers': ['sum_mismatch'],
          'waiting_for': [
            {'user_id': h.viewer, 'expenses': 1, 'drafts': 0},
          ],
          'not_counted': <String>[],
          'left_open': <Json>[],
        };
        return h;
      }, size: tall);
      expect(find.textContaining('지우고 새로 적으면 정산할 수 있어요'), findsOneWidget);
      expect(find.textContaining('계정을 지운'), findsNothing);
      expect(find.text('경비 열기'), findsOneWidget);
    });

    for (final mine in [true, false]) {
      testWidgets('환율을 정하지 못해 빠지는 경비의 수를 말한다: 내가 적은 것 $mine', (tester) async {
        await show(tester, () {
          final h = _ready()..hasDraft = mine;
          h.book['start']['drafts_not_counted'] = {
            'count': 2,
            'mine': [if (mine) id(81)],
          };
          return h;
        }, size: tall);
        expect(find.textContaining('환율을 정하지 않은 경비 2건은'), findsOneWidget);
        expect(
          find.textContaining("내가 적은 것: '환율 대기'"),
          mine ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('빠지는 경비만 있으면 정산할 경비가 없다고 하지 않는다', (tester) async {
      await show(tester, () {
        final h = LeaverFixture(_pending);
        h.book['start']
          ..['left_open'] = <Json>[]
          ..['not_counted'] = [h.bills.first['id']];
        return h;
      }, size: tall);
      expect(find.text('남은 사람끼리 주고받을 돈이 없어요'), findsOneWidget);
      expect(find.textContaining('넣지 않은 경비가 있어요'), findsOneWidget);
      expect(find.text('정산할 경비가 없어요'), findsNothing);
    });

    testWidgets('지난 정산 창에서 시작할 때도 남는 것을 버튼보다 먼저 보여 준다', (tester) async {
      await show(
        tester,
        () {
          final h = _ready();
          h.book['start']['not_counted'] = [h.bills.first['id']];
          return h;
        },
        at: _At.records,
        size: tall,
      );
      final start = tester.getTopLeft(find.text('묶음 정산 시작')).dy;
      for (final shown in [
        find.text('따로 해결할 돈'),
        find.textContaining('넣지 않은 경비가 있어요'),
      ]) {
        expect(tester.getTopLeft(shown).dy, lessThan(start));
      }
    });

    testWidgets('아무도 확인할 수 없는 경비는 넣지 않았다고 이름을 들어 말한다', (tester) async {
      await show(tester, () {
        final h = _ready();
        final bill = h.bills.first..['title'] = '택시';
        h.book['start']['not_counted'] = [bill['id']];
        return h;
      }, size: tall);
      expect(
        find.textContaining("금액을 확인할 수 없어 넣지 않은 경비가 있어요: '택시'"),
        findsOneWidget,
      );
      expect(find.text('이 금액으로 정산하기'), findsOneWidget);
    });
  });

  group('여기서 마무리', () {
    testWidgets('무엇이 남는지 보여 주고, 두 번 눌러도 한 번만 마무리한다', (tester) async {
      final h = await show(tester, () => LeaverFixture(_partly), size: tall);
      expect(find.text('따로 해결할 돈'), findsOneWidget);
      expect(find.text('이전 멤버 → 영희'), findsOneWidget);
      final button = tester.getCenter(find.text('여기서 마무리'));
      await tester.tapAt(button);
      await tester.tapAt(button);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('이전 멤버 → 영희 300원'),
        ),
        findsOneWidget,
      );
      final confirm = tester.getCenter(
        find.widgetWithText(FilledButton, '마무리하기'),
      );
      await tester.tapAt(confirm);
      await tester.tapAt(confirm);
      await tester.pumpAndSettle();
      expect(h.writes.single.$1, 'finish_settlement_batch');
      expect(h.writes.single.$2.keys.toSet(), {
        'p_batch_id',
        'p_expected_batch_version',
        'p_request_id',
      });
      expect(find.text('정산을 마무리했어요'), findsOneWidget);
      expect(find.textContaining(_none), findsOneWidget);
      expect(find.text('이 글 보내기'), findsNothing);
      expect(find.text('여기서 마무리'), findsNothing);
      expect(find.text('정산 취소하기'), findsNothing);
    });

    testWidgets('답을 잃어도 같은 요청으로 다시 묻는다', (tester) async {
      final h = await show(tester, () => LeaverFixture(_partly), size: tall);
      h.lose = true;
      await tap(tester, '여기서 마무리');
      await yes(tester, '마무리하기');
      expect(find.textContaining('기록됐는지 확인하지 못했어요'), findsOneWidget);
      expect(find.text('정산을 마무리했어요'), findsNothing);
      // 마무리됐는지 모르는 동안 취소로 갈아탈 수 없다.
      await tester.tap(find.text('정산 취소하기'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      await tap(tester, '여기서 마무리');
      await yes(tester, '마무리하기');
      expect(h.writes, hasLength(2));
      expect(h.writes.last.$2, h.writes.first.$2);
      expect(h.applied, hasLength(1));
      expect(find.text('정산을 마무리했어요'), findsOneWidget);
    });

    for (final why in [
      'stale',
      'nothing_received',
      'nobody_left',
      'batch_state',
    ]) {
      testWidgets('서버가 $why로 거절하면 기록하지 않았다고 말한다', (tester) async {
        final h = await show(tester, () => LeaverFixture(_partly), size: tall);
        h.refuse = why;
        await tap(tester, '여기서 마무리');
        await yes(tester, '마무리하기');
        expect(find.textContaining('방금 누른 것은 기록하지 않았어요'), findsOneWidget);
        expect(h.applied, isEmpty);
      });
    }

    testWidgets('돌아가기를 누르면 아무것도 기록하지 않는다', (tester) async {
      final h = await show(tester, () => LeaverFixture(_partly), size: tall);
      await tap(tester, '여기서 마무리');
      await tester.tap(find.text('돌아가기'));
      await tester.pumpAndSettle();
      expect(h.writes, isEmpty);
    });

    testWidgets('여행장이 아니면 마무리도 취소도 없고, 받은 돈은 표시할 수 있다', (tester) async {
      final h = await show(
        tester,
        () => LeaverFixture(_partly, as: 1),
        size: tall,
      );
      expect(find.text('여기서 마무리'), findsNothing);
      expect(find.text('정산 취소하기'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, '받았어요'), findsOneWidget);
      expect(h.writes, isEmpty);
    });

    testWidgets('아직 아무도 받지 않았으면 취소하고 다시 정산하라고 한다', (tester) async {
      await show(
        tester,
        () => LeaverFixture('open, the debtor left'),
        size: tall,
      );
      expect(find.text('여기서 마무리'), findsNothing);
      expect(find.textContaining('취소하면 남은 사람끼리 다시'), findsOneWidget);
      expect(find.text('정산 취소하기'), findsOneWidget);
    });

    testWidgets('예전 이름의 값이 달라도 지금 할 수 있다는 것만 따른다', (tester) async {
      await show(tester, () {
        final h = LeaverFixture(_partly);
        h.active!.addAll({
          'status': 'review',
          'review_reason': 'departed',
          'can_cancel': false,
          'remaining_transfers': <Json>[],
        });
        return h;
      }, size: tall);
      expect(find.text('여기서 마무리'), findsOneWidget);
      expect(find.text('정산 취소하기'), findsOneWidget);
    });

    testWidgets('모두 남아 있으면 정산 화면은 그대로다', (tester) async {
      await show(
        tester,
        () => LeaverFixture('control: open, everybody here'),
        size: tall,
      );
      expect(find.text('여기서 마무리'), findsNothing);
      expect(find.text('정산 취소하기'), findsNothing);
      expect(find.text('이 글 보내기'), findsOneWidget);
    });
  });

  group('같은 돈을 두 번 묻지 않는다', () {
    testWidgets('떠난 사람의 돈은 글에 적지 않는다', (tester) async {
      final shared = sharing(tester);
      await show(tester, () {
        final h = LeaverFixture(_opened);
        final now = h.active!['now'] as Json;
        for (final list in [
          h.active!['transfers'],
          h.active!['remaining_transfers'],
          now['transfers'],
        ]) {
          if ((list as List).isEmpty) continue;
          list.add({
            ...list.first as Json,
            'transfer_id': mealId,
            'from_user_id': payer,
            'amount_minor': '777',
            if ((list.first as Json).containsKey('from_here'))
              'from_here': false,
          });
        }
        return h;
      }, size: tall);
      await tap(tester, '이 글 보내기');
      expect(shared.single, contains('영희 → 민수 100원'));
      expect(shared.single, isNot(contains('777')));
    });

    testWidgets('그사이 마무리됐으면 글을 보내지 않는다', (tester) async {
      final shared = sharing(tester);
      final h = await show(tester, () => LeaverFixture(_opened), size: tall);
      final before = h.active!;
      h.book
        ..['active_batch'] = null
        ..['batch_history'] = [
          {
            ...before,
            'status': 'closed',
            'closed_at': '2027-01-01T00:00:00Z',
            'batch_version': '2',
            'transfers': <Json>[],
            'remaining_transfers': <Json>[],
            'now': {
              ...before['now'] as Json,
              'status': 'closed',
              'finished_at': '2027-01-01T00:00:00Z',
              'can_cancel': false,
              'transfers': [
                for (final t in before['now']['transfers'] as List)
                  {...t as Json, 'state': 'left_open', 'can_confirm': false},
              ],
            },
          },
        ]
        ..['start'] = {
          'ready': true,
          'blockers': <String>[],
          'waiting_for': <Json>[],
          'not_counted': <String>[],
          'left_open': <Json>[],
        };
      h.revision++;
      await tap(tester, '이 글 보내기');
      expect(shared, isEmpty);
      expect(find.textContaining('글을 보내지 않았어요'), findsOneWidget);
    });
  });

  LeaverFixture cancelling() {
    final h = LeaverFixture(_partly);
    for (final data in [h.active!, h.active!['now'] as Json]) {
      data.addAll({'status': 'cancelling', 'can_cancel': false});
    }
    h.active!['remaining_transfers'] = <Json>[];
    return h;
  }

  testWidgets('취소하는 동안 답이 없으면 무엇이 남는지 보고 마무리할 수 있다', (tester) async {
    final h = await show(tester, cancelling, size: tall);
    expect(find.textContaining('정산을 취소하고 있어요'), findsOneWidget);
    expect(find.text('이전 멤버 → 영희'), findsOneWidget);
    await tap(tester, '여기서 마무리');
    expect(find.textContaining('돌려주지 않은 돈은 받은 것으로 남아요'), findsOneWidget);
    await yes(tester, '마무리하기');
    expect(h.writes.single.$1, 'finish_settlement_batch');
    expect(find.text('정산을 마무리했어요'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    for (final (name, make) in <(String, LeaverFixture Function())>[
      ('시작 전', _ready),
      ('받는 중', () => LeaverFixture(_partly)),
      ('취소 중', cancelling),
      ('마무리 뒤', () => LeaverFixture(_finished)),
    ]) {
      testWidgets('320 너비, 가장 큰 글자에서도 넘치지 않는다: $name ${dark ? '어둡게' : '밝게'}', (
        tester,
      ) async {
        await show(
          tester,
          make,
          size: const Size(320, 640),
          scale: 2,
          dark: dark,
        );
        for (var i = 0; i < 14; i++) {
          expect(tester.takeException(), isNull);
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -400),
          );
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}

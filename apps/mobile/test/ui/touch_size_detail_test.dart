import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_controller.dart';
import 'package:moyeo/presentation/personal_history/detailed_visit_bulk_screen.dart';
import 'package:moyeo/presentation/profile/widgets/profile_info_card.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/schedule/viewmodels/place_ratings_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/photo_upload_section.dart';
import 'package:moyeo/presentation/trip_list/widgets/trip_invite_dialog.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../tool/profile_support/fixture.dart';
import '../performance/preview_fixture.dart' show stripedJpeg;
import '../presentation/dashboard/home_phase_fixture.dart';
import '../presentation/global_trip/fake_global_trip_gateway.dart';
import '../support/golden_fonts.dart';
import 'touch_size_fixture.dart';

class _Launcher extends UrlLauncherPlatform {
  final opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(Uri.parse(url).host);
    return true;
  }
}

class _Ratings extends PlaceRatingsViewModel {
  _Ratings(this.sent);

  final List<int> sent;

  @override
  Future<List<PlaceRating>> build(String arg) async => const [];

  Future<Result<void, Exception>> _send(int rating) async {
    sent.add(rating);
    state = AsyncData([
      if (rating > 0)
        PlaceRating(
          userId: profileViewer,
          rating: rating,
          name: '하늘',
          avatarUrl: '',
        ),
    ]);
    return const Result.success(null);
  }

  @override
  Future<Result<void, Exception>> upsertRating(int rating) => _send(rating);

  @override
  Future<Result<void, Exception>> deleteRating() => _send(0);
}

Widget _page(Widget child) =>
    Scaffold(body: SafeArea(child: SingleChildScrollView(child: child)));

const _workspace = TripWorkspace(
  trip: Trip(
    id: profileTrip,
    title: '도쿄 여행',
    startDate: '2026-12-27',
    endDate: '2026-12-29',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(
      id: profileViewer,
      name: '하늘',
      role: 'owner',
      status: 'accepted',
    ),
    TripMember(id: 'friend', name: '바다', role: 'editor', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [_meal],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

const _meal = Expense(
  id: 'meal',
  tripId: profileTrip,
  title: '저녁 식사',
  totalAmount: 12000,
  currency: 'KRW',
  fxRate: 1,
  amountBase: 12000,
  paidBy: profileViewer,
  createdBy: profileViewer,
  visibility: ExpenseVisibility.trip,
  splitType: 'equal',
  expenseDate: '2026-12-28',
  note: '',
  payerType: 'individual',
  payMethod: 'cash',
  isDeposit: false,
  splitMembers: [profileViewer, 'friend'],
  settlementStatus: 'unsplit',
  paymentType: 'personal',
);

File _picture() {
  final folder = Directory.systemTemp.createTempSync('touch-size');
  addTearDown(() => folder.deleteSync(recursive: true));
  return File('${folder.path}/photo.jpg')
    ..writeAsBytesSync(stripedJpeg(640, 480));
}

void main() {
  setUpAll(loadGoldenFonts);

  Future<(_Launcher, List<int>)> openDetail(
    TouchApp app, {
    bool wishlist = false,
  }) async {
    final launcher = _Launcher();
    final before = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = before);
    final ratings = <int>[];
    app.server.schedules = [
      visit(1, '09:30', '우에노 공원', place: 'cafe')
        ..['description'] = jsonEncode({
          'links': [
            for (final (host, comment) in [
              ('one.example', '야경'),
              ('two.example', ''),
            ])
              {'type': 'blog', 'url': 'https://$host/a', 'comment': comment},
          ],
        }),
    ];
    await app.open(
      home: const TripScheduleDetailScreen(
        tripId: profileTrip,
        scheduleId: 'visit-1',
      ),
      overrides: [
        placeRatingsViewModelProvider.overrideWith(() => _Ratings(ratings)),
      ],
    );
    return (launcher, ratings);
  }

  touchTest('일정 상세의 수정·삭제·대표 사진은 펼쳤을 때도 접었을 때도 따로 눌린다', (tester, app) async {
    await openDetail(app);
    final picker = app.server.picker;
    final edit = button(find.byIcon(Icons.edit_rounded));
    final delete = button(find.byIcon(Icons.delete_outline_rounded).first);
    await app.edges(button(find.byIcon(Icons.camera_alt_rounded)), (side) {
      expect(picker.opened, 1, reason: side);
      picker.opened = 0;
    });

    Future<void> header() async {
      for (final (target, title) in [
        (edit, '일정 정보 수정'),
        (delete, '정말로 이 일정을 삭제하시겠습니까?'),
      ]) {
        for (final toward in const [
          Offset(-21, 0),
          Offset(21, 0),
          Offset(0, -21),
          Offset(0, 21),
        ]) {
          await app.press(tester.getCenter(target) + toward);
          expect(find.text(title), findsOneWidget, reason: '$title $toward');
          await app.back();
        }
      }
      final left = reach(tester.getRect(edit));
      final right = reach(tester.getRect(delete));
      expect(right.left - left.right, closeTo(8, .01));
      await app.press(Offset(left.right + 4, left.center.dy));
      expect(find.text('일정 정보 수정'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(picker.opened, 0);
    }

    await header();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await header();
    expect(app.server.writes, isEmpty);
  });

  touchTest('일정 상세의 검색과 링크, 사진 추가', (tester, app) async {
    final (launcher, _) = await openDetail(app);
    final writes = app.server.writes;
    for (final (text, host) in [
      ('유튜브 검색', 'www.youtube.com'),
      ('네이버 검색', 'search.naver.com'),
      ('야경', 'one.example'),
      ('블로그 리뷰 보기', 'two.example'),
    ]) {
      await app.edges(button(find.text(text)), (side) {
        expect(launcher.opened, [host], reason: side);
        launcher.opened.clear();
      });
    }
    var removed = 0;
    await app.edges(button(find.byIcon(Icons.delete_outline_rounded).at(1)), (
      side,
    ) {
      expect(writes, hasLength(++removed), reason: side);
      expect(launcher.opened, isEmpty, reason: side);
    });

    final add = button(find.text('+ 추가').first);
    await app.edges(add, (side) async {
      expect(find.text('추가 완료'), findsOneWidget, reason: side);
      await app.back();
    });
    final photo = button(
      find.descendant(
        of: find.byType(PhotoUploadSection, skipOffstage: false),
        matching: find.text('+ 추가', skipOffstage: false),
        skipOffstage: false,
      ),
    );
    await app.edges(photo, (side) {
      expect(app.server.picker.opened, 1, reason: side);
      app.server.picker.opened = 0;
    });

    await app.show(add);
    final before = tester.getRect(add);
    await tester.dragFrom(
      reach(before).topCenter + const Offset(0, 1),
      const Offset(0, -80),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(add).top, lessThan(before.top));
    expect(find.text('추가 완료'), findsNothing);
  });

  touchTest('별 다섯은 각각 44씩 따로 눌리고 같은 별은 취소한다', (tester, app) async {
    final (_, ratings) = await openDetail(app);
    Finder star(int index) => find
        .byWidgetPredicate((widget) => widget is Icon && widget.size == 26)
        .at(index);
    for (var index = 0; index < 5; index++) {
      var mine = false;
      await app.edges(star(index), (side) {
        expect(ratings, [mine ? 0 : index + 1], reason: '별 ${index + 1} $side');
        ratings.clear();
        mine = !mine;
      });
    }
    await app.show(star(0));
    for (var index = 0; index < 5; index++) {
      final box = tester.getRect(star(index));
      expect(reach(box).left, greaterThanOrEqualTo(0));
      expect(reach(box).right, lessThanOrEqualTo(app.size.width));
      if (index > 0) {
        expect(box.left - tester.getRect(star(index - 1)).left, 44);
      }
    }
    final title = tester.getRect(find.text('장소 평점 매기기'));
    final first = tester.getRect(star(0));
    if (first.top > title.bottom) expect(first.left, closeTo(title.left, .01));
  });

  touchTest('일정 사진을 크게 본 창은 닫기 둘레에서만 닫힌다', (tester, app) async {
    final file = _picture();
    await app.open(
      home: Scaffold(
        body: SafeArea(
          child: CustomScrollView(
            slivers: [
              PhotoUploadSection(
                tripId: profileTrip,
                schedule: const ScheduleItem(
                  id: 'visit',
                  tripId: profileTrip,
                  title: '공원',
                  description: '',
                  startAt: null,
                  endAt: null,
                  sortOrder: 0,
                  createdBy: profileViewer,
                  status: 'confirmed',
                ),
                associatedPhotos: [
                  Photo(
                    id: 'photo',
                    tripId: profileTrip,
                    storagePath: '',
                    uploadedBy: profileViewer,
                    uploadedAt: stamp,
                    lat: null,
                    lng: null,
                    takenAt: null,
                    displayUrl: 'file://${file.path}',
                    thumbnailUrl: 'file://${file.path}',
                  ),
                ],
                isViewer: false,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        FileImage(file),
        tester.element(find.byType(PhotoUploadSection)),
      ),
    );
    Future<void> enlarge() => app.press(
      tester.getCenter(
        find.descendant(
          of: find.byType(SliverGrid),
          matching: find.byType(GestureDetector),
        ),
      ),
    );
    await app.closeEdges(enlarge);

    await enlarge();
    final close = reach(tester.getRect(find.byIcon(Icons.close)));
    final picture = tester.getRect(find.byType(InteractiveViewer));
    for (final point in [
      picture.center,
      close.centerLeft - const Offset(3, 0),
      close.bottomCenter + const Offset(0, 3),
    ]) {
      await app.press(point);
      expect(find.byType(InteractiveViewer), findsOneWidget, reason: '$point');
    }
  });

  touchTest('경비 카드의 정산 편집은 카드를 열지 않는다', (tester, app) async {
    await app.open(
      home: _page(
        Padding(
          padding: const EdgeInsets.all(16),
          child: ExpenseItemCard(
            expense: _meal,
            workspace: _workspace,
            userBaseCurrency: 'KRW',
            rates: const {},
            currencyLedgerLookupComplete: true,
          ),
        ),
      ),
    );
    final edit = find.byIcon(Icons.edit_note);
    await app.edges(edit, (side) async {
      expect(find.byType(ExpenseSplitEditor), findsOneWidget, reason: side);
      expect(app.openedPages, isEmpty, reason: side);
      await app.back();
    });
    await app.press(
      reach(tester.getRect(edit)).centerLeft - const Offset(5, 0),
    );
    expect(app.openedPages, hasLength(1));
  });

  touchTest('경비 상세의 분담 방식 두 칸', (tester, app) async {
    await app.open(
      home: const ExpenseDetailScreen(
        tripId: profileTrip,
        expenseId: '00000000-0000-4000-8000-000000000005',
      ),
    );
    await app.tap(find.text('기준 통화 분담 변경'));
    final equal = button(find.text('공평한 1/N'));
    final custom = button(find.text('각자 메뉴 금액 입력'));
    final amounts = find.descendant(
      of: find.byType(LedgerAllocationEditor),
      matching: find.byType(TextField),
    );
    await app.tap(equal);
    await app.edges(custom, (side) async {
      expect(amounts, findsWidgets, reason: side);
      await app.tap(equal);
      expect(amounts, findsNothing);
    });
    await app.tap(custom);
    await app.edges(equal, (side) async {
      expect(amounts, findsNothing, reason: side);
      await app.tap(custom);
      expect(amounts, findsWidgets);
    });
  });

  touchTest('프로필 사진의 카메라', (tester, app) async {
    await app.open(
      home: _page(
        const ProfileInfoCard(
          profile: UserProfile(
            id: profileViewer,
            email: 'me@example.invalid',
            name: '하늘',
            createdAt: stamp,
          ),
          activeTripBadge: '여행 중',
        ),
      ),
    );
    final avatar = find.byType(AppAvatar);
    await app.edges(
      avatar,
      (side) async {
        expect(find.text('앨범에서 선택'), findsOneWidget, reason: side);
        await app.back();
      },
      area:
          (box) => Rect.fromLTRB(
            box.right - 44,
            box.bottom - 44,
            box.right,
            box.bottom,
          ),
    );
    await app.press(tester.getRect(avatar).topLeft + const Offset(30, 30));
    expect(find.text('앨범에서 선택'), findsNothing);
  });

  touchTest('지난 여행의 목적지는 삭제와 겹치지 않고 저장하는 동안 쉰다', (tester, app) async {
    var picks = 0;
    await app.open(
      home: DetailedVisitBulkScreen(
        onPickDestinations: (_, _) async {
          picks++;
          return [
            GlobalDestinationSelection.catalog(
              city(id: 'zurich', country: 'CH', name: '취리히'),
            ),
          ];
        },
      ),
    );
    await app.tap(find.text('상세 여행 행 추가'));
    final destination = button(find.byIcon(Icons.place_outlined));
    Rect downward(Rect box) => Rect.fromLTWH(box.left, box.top, box.width, 44);
    await app.edges(destination, (side) {
      expect(picks, 2, reason: side);
      picks = 1;
    }, area: downward);

    final controller =
        ProviderScope.containerOf(
            tester.element(find.byType(DetailedVisitBulkScreen)),
          ).read(detailedVisitBulkControllerProvider.notifier)
          ..setPeriodPart(0, start: true, value: DateTime(2024, 1, 1))
          ..setPeriodPart(0, start: false, value: DateTime(2024, 1, 2));
    app.server.holdWrite = Completer();
    final saving = controller.save();
    await tester.pump();
    final area = downward(tester.getRect(destination));
    for (final point in [area.topCenter, area.bottomCenter]) {
      await tester.tapAt(point + Offset(0, point == area.topCenter ? 1 : -1));
      await tester.pump();
    }
    expect(picks, 1);
    app.server.holdWrite!.complete();
    await saving;
    await tester.pumpAndSettle();

    await app.press(
      tester.getRect(find.byTooltip('상세 여행 행 삭제')).bottomCenter -
          const Offset(0, 1),
    );
    expect(picks, 1);
    expect(find.text('상세 여행 1'), findsNothing);
  });

  Widget opener(void Function(BuildContext context, WidgetRef ref) open) =>
      Scaffold(
        body: Center(
          child: Consumer(
            builder:
                (context, ref, _) => TextButton(
                  onPressed: () => open(context, ref),
                  child: const Text('열기'),
                ),
          ),
        ),
      );

  touchTest('초대 코드 창의 닫기', (tester, app) async {
    await app.open(
      home: opener(
        (context, _) => showDialog<void>(
          context: context,
          builder: (_) => const TripInviteDialog(),
        ),
      ),
    );
    await app.closeEdges(() => app.tap(find.text('열기')));
  });

  touchTest('여행 관리 창의 닫기와 표지 제거', (tester, app) async {
    app.server.picker.file = _picture();
    await app.open(
      home: opener(
        (context, ref) =>
            showWorkspaceSettingsDialog(context, ref, _workspace, true),
      ),
      overrides: [
        globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
      ],
    );
    await app.closeEdges(() => app.tap(find.text('열기')));

    await app.tap(find.text('열기'));
    final choose = find.text('파일 선택');
    final remove = find.byIcon(Icons.close).last;
    await app.tap(choose);
    await app.edges(remove, (side) async {
      expect(find.text('선택한 파일 없음'), findsOneWidget, reason: side);
      expect(app.server.picker.opened, 1, reason: side);
      app.server.picker.opened = 0;
      await app.tap(choose);
    });

    await app.show(remove);
    final area = reach(tester.getRect(remove));
    final cover = tester.getRect(
      find.ancestor(of: remove, matching: find.byType(Stack)).first,
    );
    expect(area.top, greaterThanOrEqualTo(cover.top));
    expect(area.right, lessThanOrEqualTo(cover.right));
    await tester.dragFrom(
      area.topLeft + const Offset(1, 1),
      const Offset(0, 60),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(remove).center.dy, greaterThan(area.center.dy));
    expect(find.text('선택한 파일 없음'), findsNothing);
  });

  touchTest('손대지 않은 환율 통화와 함께 나눌 멤버는 이미 44까지 눌린다', (tester, app) async {
    await app.open(
      home: _page(
        const DashboardFxCalculatorCard(
          state: TripDashboardState(
            ratesLoading: false,
            destinationCurrenciesLoading: false,
            destinationCurrencies: ['CNY', 'JPY'],
            sourceCurrency: 'CNY',
            targetCurrency: 'JPY',
            userBaseCurrency: 'KRW',
            rates: {'KRW': 1, 'CNY': 0.005, 'JPY': 0.11},
          ),
        ),
      ),
    );
    await app.tap(find.byType(DashboardFxCalculatorCard));
    final currency = find.byKey(const ValueKey('fx-source-currency'));
    debugPrint(
      'MEASURED 환율 ${app.size.width} ${app.scale} ${tester.getSize(currency)}',
    );
    await app.edges(currency, (side) async {
      expect(
        find.widgetWithText(ListTile, 'JPY'),
        findsOneWidget,
        reason: side,
      );
      await app.back();
    });
  });

  Future<void> members(WidgetTester tester, TouchApp app) async {
    final chip = find.byType(FilterChip).first;
    await app.show(chip);
    debugPrint(
      'MEASURED 멤버 ${app.size.width} ${app.scale} ${tester.getSize(chip)}',
    );
    var selected = tester.widget<FilterChip>(chip).selected;
    await app.edges(
      chip,
      (side) {
        selected = !selected;
        expect(
          tester.widget<FilterChip>(chip).selected,
          selected,
          reason: side,
        );
      },
      area:
          (box) =>
              Rect.fromCenter(center: box.center, width: box.width, height: 44),
    );
  }

  touchTest('지출 입력의 멤버 선택', (tester, app) async {
    await app.open(home: const AddExpenseScreen(tripId: profileTrip));
    await members(tester, app);
    // 폭 320에서 글자를 키우면 맨 위 안내 문장이 전부터 한 줄보다 길다.
    if (app.size.width == 320) tester.takeException();
  });

  touchTest('일정에서 여는 경비 창의 멤버 선택', (tester, app) async {
    await openDetail(app);
    await app.tap(find.textContaining('연동 경비 추가'));
    await members(tester, app);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/photos/screens/trip_photos_tab.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_form_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_item_card.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../support/golden_fonts.dart';
import 'add_rows_fixture.dart';
import 'press_fixture.dart' show showPictures;

const _tabs = {'사진': '사진 추가', '위시리스트': '물건 추가', '경비': '경비 추가'};

Future<void> _visit(WidgetTester t, String name) async {
  await t.tap(
    find.descendant(
      of: find.byType(WorkspaceTabBar),
      matching: find.text(name),
    ),
  );
  if (name == '사진') {
    await t.pump();
    await showPictures(t);
  }
  await t.pumpAndSettle();
}

Finder _last(String name) => switch (name) {
  '사진' =>
    find
        .descendant(
          of: find.byType(SliverGrid),
          matching: find.byType(PressInk),
        )
        .last,
  '위시리스트' => find.ancestor(
    of: find.text('선물 11'),
    matching: find.byType(ShoppingItemCard),
  ),
  _ => find.ancestor(
    of: find.text('간식 11'),
    matching: find.byType(ExpenseItemCard),
  ),
};

Future<void> _checkEnd(WidgetTester t, String tab, Rect row) async {
  final nested = t.state<NestedScrollViewState>(find.byType(NestedScrollView));
  final list = nested.innerController.positions.single;
  for (var i = 0; i < 8; i++) {
    await t.flingFrom(
      Offset(row.center.dx, row.top - 32),
      const Offset(0, -900),
      2500,
    );
    if (tab == '사진') await showPictures(t);
    await t.pumpAndSettle();
    if (list.extentAfter == 0) break;
  }
  expect(list.extentAfter, 0);
  final last = t.getRect(_last(tab));
  expect(
    last.top,
    greaterThanOrEqualTo(t.getRect(find.byType(WorkspaceTabBar)).bottom),
  );
  expect(last.bottom, lessThanOrEqualTo(row.top));
  final offset = list.pixels;
  await _visit(t, '홈');
  expect(find.byTooltip(_tabs[tab]!), findsNothing);
  await _visit(t, tab);
  expect(nested.innerController.positions.single.pixels, offset);
  expect(t.getRect(_last(tab)), last);
  final messenger = ScaffoldMessenger.of(
    t.element(find.byTooltip(_tabs[tab]!)),
  );
  messenger.showSnackBar(const SnackBar(content: Text('저장했어요')));
  await t.pumpAndSettle();
  expect(t.getRect(find.byType(SnackBar)).bottom, lessThanOrEqualTo(row.top));
  messenger.removeCurrentSnackBar();
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadGoldenFonts);
  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    duo,
    Size(951, 669),
  ]) {
    for (final scale in [1.0, 1.2]) {
      for (final dark in [false, true]) {
        rowTest('마지막 줄과 알림은 추가 위, 왕복해도 제자리 $size $scale dark=$dark', (
          t,
          server,
        ) async {
          await server.open(t, size, scale, dark);
          await _visit(t, '일정');
          final row = t.getRect(find.byTooltip('일정 추가'));
          expect(row.height, greaterThanOrEqualTo(44));
          expect(
            row.right,
            lessThanOrEqualTo(size.width - t.view.padding.right),
          );
          expect(
            row.bottom,
            lessThanOrEqualTo(size.height - t.view.padding.bottom),
          );
          for (final entry in _tabs.entries) {
            await _visit(t, entry.key);
            final action = find.byTooltip(entry.value);
            final bounds = t.getRect(
              action.evaluate().isEmpty
                  ? find.byType(FloatingActionButton)
                  : action,
            );
            expect(bounds, row, reason: entry.key);
            expect(action.hitTestable(), findsOneWidget);
            expect(find.byType(FloatingActionButton), findsNothing);
            await _checkEnd(t, entry.key, row);
          }
        });
      }
    }
  }

  for (final role in ['viewer', 'editor']) {
    final guest = role == 'viewer';
    rowTest('넣을 단추가 없는 사람에게 넣어 보라고 하지 않는다: $role', (t, server) async {
      server
        ..role = role
        ..empty = true
        ..schedules = [];
      await server.open(t, const Size(390, 844), 1, false);
      void says(String toGuest, String toMate, String? button) {
        expect(find.text(toGuest), guest ? findsOneWidget : findsNothing);
        expect(find.text(toMate), guest ? findsNothing : findsOneWidget);
        if (button != null) {
          expect(
            find.byTooltip(button),
            guest ? findsNothing : findsOneWidget,
          );
        }
      }

      const waits = '여행장이나 메이트가 넣으면 여기에 보여요.';
      says(waits, '일정 탭에서 새로운 경로를 추가해 보세요!', null);
      await _visit(t, '일정');
      says(waits, '첫 번째 일정을 추가해보세요.', '일정 추가');
      await t.tap(find.text('가고 싶은 곳'));
      await t.pumpAndSettle();
      says(waits, '가고 싶은 장소를 추가하고 투표를 시작해보세요.', '일정 추가');
      await _visit(t, '사진');
      says(
        '업로드된 사진이 없어요.\n여행장이나 메이트가 올리면 여기에 보여요.',
        '업로드된 사진이 없어요.\n첫 번째 추억을 공유해 보세요!',
        '사진 추가',
      );
    });
  }

  for (final entry in _tabs.entries) {
    final tab = entry.key;
    final add = find.byTooltip(entry.value);
    rowTest('$tab 네 변을 연달아 눌러도 한 번만 연다', (t, server) async {
      await server.open(t, duo, 1.2, false);
      await _visit(t, tab);
      final rect = t.getRect(add);
      for (final point in [
        rect.centerLeft + const Offset(1, 0),
        rect.centerRight - const Offset(1, 0),
        rect.topCenter + const Offset(0, 1),
        rect.bottomCenter - const Offset(0, 1),
      ]) {
        await t.tapAt(point);
        await t.tapAt(point);
        await t.pumpAndSettle();
        if (tab == '경비') {
          final sheet = find.byType(BottomSheet, skipOffstage: false);
          expect(sheet, findsOneWidget);
          expect(server.router.routes, isEmpty);
          Navigator.of(t.element(sheet)).pop();
          await t.pumpAndSettle();
          expect(sheet, findsNothing);
        } else {
          final dialog = find.byType(Dialog, skipOffstage: false);
          expect(dialog, findsOneWidget);
          if (tab == '사진') {
            expect(find.text('앨범에서 선택하기'), findsOneWidget);
            expect(find.text('카메라로 촬영하기'), findsOneWidget);
          } else {
            expect(find.byType(ShoppingFormDialog), findsOneWidget);
            final field = find.byType(TextField).first;
            await t.tap(field);
            await t.pump();
            await t.enterText(field, '여행 기념품');
            final padding = t.view.padding;
            t.view.padding = const FakeViewPadding(right: 84);
            t.view.viewInsets = const FakeViewPadding(bottom: 280);
            await t.pumpAndSettle();
            expect(find.text('여행 기념품'), findsOneWidget);
            expect(field.hitTestable(), findsOneWidget);
            expect(
              t.getRect(field).bottom,
              lessThanOrEqualTo(duo.height - 280),
            );
            t.view.resetViewInsets();
            t.view.padding = padding;
          }
          Navigator.of(t.element(dialog)).pop();
        }
        await t.pumpAndSettle();
        expect(add.hitTestable(), findsOneWidget);
      }
    });
    rowTest('$tab 빈 목록에서 열람자로 바뀌면 물건만 추가한다', (t, server) async {
      server.empty = true;
      await server.open(t, duo, 1, false);
      await _visit(t, tab);
      expect(add.hitTestable(), findsOneWidget);
      final scope = ProviderScope.containerOf(t.element(add), listen: false);
      final open =
          t
              .widget<PressInk>(
                find.descendant(of: add, matching: find.byType(PressInk)),
              )
              .onTap!;
      server.role = 'viewer';
      await scope
          .read(currentUserTripWorkspaceProvider(profileTrip).notifier)
          .refreshSections({WorkspaceSection.members});
      await t.pumpAndSettle();
      if (tab == '위시리스트') {
        await t.tap(add);
        await t.pumpAndSettle();
        expect(find.byType(ShoppingFormDialog), findsOneWidget);
      } else {
        expect(add, findsNothing);
        open();
        await t.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(server.router.routes, isEmpty);
      }
    });
    rowTest('$tab 읽기 실패 때는 다시 시도만 가능하다', (t, server) async {
      server.failed = true;
      await server.open(t, duo, 1, false);
      await _visit(t, tab);
      expect(find.textContaining('다시'), findsWidgets);
      expect(add, findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
    });
  }

  rowTest('사진을 전송하는 동안 버튼만 사라지고 목록 높이는 그대로다', (t, server) async {
    await server.open(t, duo, 1.2, true);
    await _visit(t, '사진');
    final grid = find.descendant(
      of: find.byType(TripPhotosTab),
      matching: find.byType(CustomScrollView),
    );
    final before = t.getRect(grid);
    final add = find.byTooltip('사진 추가');
    await t.tap(add);
    await t.pumpAndSettle();
    await t.tap(find.text('앨범에서 선택하기'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('압축하고'), findsOneWidget);
    expect(add, findsNothing);
    expect(t.getRect(grid), before);
    server.upload.pending.complete(Result.failure(Exception('전송 실패')));
    await t.pump();
    await showPictures(t);
    expect(add.hitTestable(), findsOneWidget);
    expect(t.getRect(grid), before);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';

import '../../tool/profile_support/fixture.dart';
import '../support/golden_fonts.dart';
import 'route_swipe_fixture.dart';

void main() {
  setUpAll(loadGoldenFonts);

  // 접은 iPhone Duo는 오른쪽 84pt에 시계와 상태 표시를 둔다.
  const screen = Size(466, 678);
  const column = 84.0;
  const trip = '/trips/$profileTrip';
  for (final path in [
    '/visits/new',
    '/visits/new/quick',
    '/visits/new/detailed',
    '/visits/map',
    '$trip/attendance',
    '$trip/schedule/add?day=2026-12-28',
  ]) {
    testWidgets('접은 Duo의 상태 표시 아래에 글과 카드를 놓지 않는다: $path', (t) async {
      await onRoute(
        t,
        android: false,
        path: path,
        body: (router, server) async {
          final ratio = t.view.devicePixelRatio;
          t.view.physicalSize = screen * ratio;
          t.view.padding = FakeViewPadding(
            right: column * ratio,
            bottom: 34 * ratio,
          );
          router.go(path);
          await t.pumpAndSettle();

          final edge = screen.width - column + 1;
          final cards = [
            for (final card in t.renderObjectList<RenderBox>(
              find.byType(AppCard),
            ))
              if (card.localToGlobal(Offset(card.size.width, 0)).dx > edge)
                card,
          ];
          expect(cards, isEmpty);
          final covered = [
            for (final text in t.renderObjectList<RenderParagraph>(
              find.byType(RichText),
            ))
              for (final box in text.getBoxesForSelection(
                TextSelection(
                  baseOffset: 0,
                  extentOffset: text.text.toPlainText().length,
                ),
              ))
                if (text.localToGlobal(Offset(box.right, 0)).dx > edge)
                  text.text.toPlainText(),
          ];
          expect(covered, isEmpty);
        },
      );
    });
  }
}

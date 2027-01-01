import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/profile_support/fixture.dart';
import '../support/golden_fonts.dart';
import 'route_swipe_fixture.dart';

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('접은 Duo의 옆 시계는 머리가 접히면 본문에 맞는 색으로 바뀐다', (t) async {
    const path = '/trips/$profileTrip';
    await onRoute(
      t,
      android: false,
      path: path,
      body: (router, server) async {
        final ratio = t.view.devicePixelRatio;
        t.view.physicalSize = const Size(466, 678) * ratio;
        t.view.padding = FakeViewPadding(right: 84 * ratio, bottom: 34 * ratio);
        router.go(path);
        await t.pumpAndSettle();

        // 아이폰은 화면 맨 위 가운데의 값으로 상태 표시 전체의 색을 정한다.
        Brightness? behindClock() =>
            t.binding.renderViews.single.debugLayer!
                .find<SystemUiOverlayStyle>(Offset(233 * ratio, 0))
                ?.statusBarBrightness;
        expect(behindClock(), Brightness.dark);

        await t.drag(find.byType(NestedScrollView), const Offset(0, -400));
        await t.pumpAndSettle();
        expect(behindClock(), Brightness.light);

        await t.drag(find.byType(NestedScrollView), const Offset(0, 600));
        await t.pumpAndSettle();
        expect(behindClock(), Brightness.dark);
      },
    );
  });

  testWidgets('펼친 가로 Duo에서는 시각이 접힌 머리 위에 남아 흰색을 유지한다', (t) async {
    const path = '/trips/$profileTrip';
    await onRoute(
      t,
      android: false,
      path: path,
      body: (router, server) async {
        final ratio = t.view.devicePixelRatio;
        t.view.physicalSize = const Size(951, 669) * ratio;
        t.view.padding = FakeViewPadding(right: 84 * ratio, bottom: 34 * ratio);
        router.go(path);
        await t.pumpAndSettle();
        await t.drag(find.byType(NestedScrollView), const Offset(0, -400));
        await t.pumpAndSettle();
        final bar = t.widget<SliverAppBar>(find.byType(SliverAppBar));
        expect(bar.systemOverlayStyle, isNull);
      },
    );
  });

  testWidgets('일반 안드로이드의 여행 화면은 내비게이션 막대 색을 바꾸지 않는다', (t) async {
    const path = '/trips/$profileTrip';
    await onRoute(
      t,
      android: true,
      path: path,
      body: (router, server) async {
        router.go(path);
        await t.pumpAndSettle();
        for (final offset in const [Offset.zero, Offset(0, -400)]) {
          if (offset != Offset.zero) {
            await t.drag(find.byType(NestedScrollView), offset);
            await t.pumpAndSettle();
          }
          final bar = t.widget<SliverAppBar>(find.byType(SliverAppBar));
          expect(bar.systemOverlayStyle, isNull);
        }
      },
    );
  });
}

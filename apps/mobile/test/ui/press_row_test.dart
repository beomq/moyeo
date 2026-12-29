import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/profile/widgets/profile_settings_card.dart';

import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../presentation/global_trip/fake_global_trip_gateway.dart';
import '../support/golden_fonts.dart';
import 'press_fixture.dart';
import 'touch_size_fixture.dart';

/// [control]을 눌러도 같은 줄의 글자를 누른 것과 똑같이 보인다. 네모와 동그라미
/// 자신의 테두리만 조금 진해진다.
Future<void> _onlyRowReacts(
  WidgetTester tester,
  Finder control,
  Offset besideText,
) async {
  final center = tester.getCenter(control);
  final rest = await Frame.of(tester);
  Future<Frame> held(Offset point) async {
    final finger = await holdAt(tester, point);
    await tester.pump(const Duration(milliseconds: 200));
    final frame = await Frame.of(tester);
    await finger.cancel();
    await tester.pumpAndSettle();
    return frame;
  }

  final row = await held(center + besideText);
  final box = await held(center);
  expect(rest.changed(row), isNotEmpty);
  expect(
    row.changed(box).where((dot) => (dot - center).distance > 14),
    isEmpty,
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  touchTest(
    '도시 줄의 네모를 눌러도 줄만 반응한다',
    (tester, app) async {
      await app.open(
        home: const GlobalCityPickerScreen(),
        overrides: [
          globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
        ],
      );
      await _onlyRowReacts(
        tester,
        find.byType(Checkbox).first,
        const Offset(-120, 0),
      );
    },
    sizes: const [Size(390, 844)],
    scales: const [1.0],
  );

  touchTest(
    '화면 테마의 동그라미를 눌러도 줄만 반응한다',
    (tester, app) async {
      await app.open(
        home: const Scaffold(
          body: ProfileSettingsCard(
            profile: UserProfile(
              id: profileViewer,
              email: 'me@example.invalid',
              name: '하늘',
              createdAt: stamp,
            ),
          ),
        ),
      );
      await app.press(tester.getCenter(find.text('화면 테마')));
      await _onlyRowReacts(
        tester,
        find.byType(Radio<ThemeMode>).first,
        const Offset(120, 0),
      );
    },
    sizes: const [Size(390, 844)],
    scales: const [1.0],
  );
}

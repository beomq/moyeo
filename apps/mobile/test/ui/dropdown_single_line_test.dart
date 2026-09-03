import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/schedule/widgets/add_schedule_dialog.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-a',
    title: '도쿄 여행',
    startDate: '2026-07-01',
    endDate: '2026-07-03',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'creator-a', name: 'A', role: 'owner', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

class _StaticWorkspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);
}

/// caption 12pt 한 줄은 약 17px. 두 줄로 줄바꿈되면 34px까지 커진다.
void _expectSingleLine(WidgetTester tester, String label) {
  final render =
      find.text(label).evaluate().first.renderObject as RenderParagraph;
  expect(
    render.size.height,
    lessThan(24),
    reason: '"$label" 텍스트가 한 줄을 넘겼습니다: ${render.size}',
  );
}

void main() {
  group('CustomDropdownFormField 선택값 줄바꿈 방지', () {
    testWidgets('좁은 버튼(66px)에서도 두 글자 선택값이 한 줄로 렌더링된다', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 66,
                child: CustomDropdownFormField<String?>(
                  value: '오전',
                  buttonPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s4,
                  ),
                  iconSize: 14,
                  items: [
                    DropdownMenuItem(
                      value: '오전',
                      child: Text('오전', style: AppTextStyles.caption),
                    ),
                    DropdownMenuItem(
                      value: '오후',
                      child: Text('오후', style: AppTextStyles.caption),
                    ),
                  ],
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      _expectSingleLine(tester, '오전');
      expect(tester.takeException(), isNull);
    });

    testWidgets('시간 행 최소 폭(82px)에서 세 글자 선택값이 한 줄로 렌더링된다', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 82,
                child: CustomDropdownFormField<String?>(
                  value: '55분',
                  buttonPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s4,
                  ),
                  iconSize: 14,
                  items: [
                    DropdownMenuItem(
                      value: '55분',
                      child: Text('55분', style: AppTextStyles.caption),
                    ),
                  ],
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      _expectSingleLine(tester, '55분');
      expect(tester.takeException(), isNull);
    });
  });

  group('AddScheduleDialog 시간 설정 행', () {
    testWidgets('360px 화면에서 오전/시/분이 한 줄로 렌더링된다', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 700);
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserTripWorkspaceProvider.overrideWith(_StaticWorkspace.new),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const Scaffold(
              body: AddScheduleDialog(
                tripId: 'trip-a',
                initialDay: '2026-07-01',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      _expectSingleLine(tester, '오전');
      _expectSingleLine(tester, '시');
      _expectSingleLine(tester, '분');
      expect(tester.takeException(), isNull);
    });
  });
}

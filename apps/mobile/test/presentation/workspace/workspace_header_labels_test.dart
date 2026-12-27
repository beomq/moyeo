import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../support/flutter_sdk.dart';

/// Set to a directory to also write the rendered PNGs and one measurement
/// line per layout. Assertions never depend on it.
const _capture = String.fromEnvironment('WORKSPACE_LABELS_CAPTURE');
const _surface = Key('workspace-labels-capture');
const _tripId = 'trip-1';

/// WCAG AA contrast for body text.
const _readableContrast = 4.5;

void main() {
  setUpAll(() async {
    final suit = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      suit.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await suit.load();
    await (FontLoader('MaterialIcons')..addFont(
      Future.value(
        ByteData.sublistView(File(materialIconsFontPath).readAsBytesSync()),
      ),
    )).load();
  });

  group('tripStatusLabel', () {
    String? label(String start, String end, DateTime today) =>
        tripStatusLabel(startDate: start, endDate: end, today: today);

    test('counts calendar days before the trip', () {
      expect(label('2026-09-01', '2026-09-02', DateTime(2026, 8, 24)), 'D-8');
      expect(
        label('2026-09-01', '2026-09-02', DateTime(2026, 8, 31, 23, 59)),
        'D-1',
      );
      // Two calendar days that are only 47 hours apart where clocks spring
      // forward on 2026-03-08.
      expect(
        label('2026-03-09', '2026-03-10', DateTime(2026, 3, 7, 12)),
        'D-2',
      );
      expect(label('2028-03-01', '2028-03-02', DateTime(2028, 2, 28)), 'D-2');
    });

    test('the first and the last day are both 여행 중', () {
      expect(label('2026-09-01', '2026-09-02', DateTime(2026, 9, 1)), '여행 중');
      expect(
        label('2026-09-01', '2026-09-02', DateTime(2026, 9, 2, 23, 59)),
        '여행 중',
      );
      expect(
        label('2026-09-01', '2026-09-01', DateTime(2026, 9, 1, 12)),
        '여행 중',
      );
    });

    test('a finished trip is 여행 종료, never a negative count', () {
      expect(label('2026-09-01', '2026-09-02', DateTime(2026, 9, 3)), '여행 종료');
      expect(
        label('2026-09-01', '2026-09-02', DateTime(2026, 12, 22, 10)),
        '여행 종료',
      );
    });

    test('unreadable or impossible dates give no status', () {
      final today = DateTime(2026, 12, 22);
      for (final (start, end) in [
        ('', ''),
        ('not-a-date', '2026-09-02'),
        ('2026-09-01', ''),
        // DateTime.tryParse would roll these over to real dates.
        ('2026-02-30', '2026-03-05'),
        ('2026-13-01', '2027-01-05'),
        ('20260901', '20260902'),
        // An offset timestamp names a different UTC day than it spells.
        ('2026-09-01T00:00:00+09:00', '2026-09-02'),
        ('2026-09-01 and more', '2026-09-02'),
      ]) {
        expect(label(start, end, today), isNull, reason: '$start..$end');
      }
    });

    test('a reversed range never claims the trip is under way', () {
      expect(label('2026-09-05', '2026-09-01', DateTime(2026, 9, 3)), 'D-2');
      expect(label('2026-09-05', '2026-09-01', DateTime(2026, 9, 6)), '여행 종료');
    });
  });

  group('trip status on the workspace screen', () {
    testWidgets('a finished trip reads 여행 종료, never a negative D-day', (
      tester,
    ) async {
      await _mountScreen(tester);

      expect(find.text('여행 종료'), findsOneWidget);
      expect(find.textContaining('D--'), findsNothing);
      expect(
        find.text('2026-09-01 — 2026-09-02 • 여행 종료'),
        findsOneWidget,
        reason: 'the collapsed title carries the same status',
      );
    });

    testWidgets('the status follows the trip dates as they change', (
      tester,
    ) async {
      final container = await _mountScreen(tester);
      final now = DateTime.now();
      String day(int offset) {
        final date = DateTime.utc(now.year, now.month, now.day + offset);
        return date.toIso8601String().substring(0, 10);
      }

      // A day on either side keeps the range true across a midnight rollover;
      // the exact first-day and last-day boundaries are unit tested.
      container.read(_workspaceProvider.notifier).state = _workspace(
        start: day(-1),
        end: day(1),
      );
      await tester.pump();
      expect(find.text('여행 중'), findsOneWidget);
      expect(find.text('여행 종료'), findsNothing);

      container.read(_workspaceProvider.notifier).state = _workspace(
        start: day(3),
        end: day(5),
      );
      await tester.pump();
      final upcoming = tester.widget<Text>(
        find.descendant(of: _statusPill(), matching: find.byType(Text)),
      );
      expect(upcoming.data, matches(RegExp(r'^D-[1-9]\d*$')));
      expect(find.text('여행 중'), findsNothing);
    });

    testWidgets('unreadable dates show no status instead of inventing one', (
      tester,
    ) async {
      await _mountScreen(
        tester,
        workspace: _workspace(start: '', end: 'not-a-date'),
      );

      expect(_statusPill(), findsNothing);
      expect(find.text('여행 중'), findsNothing);
      expect(find.text('여행 종료'), findsNothing);
      expect(find.textContaining('D-'), findsNothing);
      expect(
        find.textContaining('•'),
        findsNothing,
        reason: 'the collapsed title must not keep a dangling separator',
      );
    });

    testWidgets(
      'switching owner to viewer swaps actions and keeps the status',
      (tester) async {
        final container = await _mountScreen(
          tester,
          size: const Size(320, 640),
        );
        expect(_action('여행 관리'), findsOneWidget);
        expect(find.text('멤버 초대'), findsOneWidget);

        container.read(_identityProvider.notifier).state = _viewerIdentity;
        await tester.pump();
        await tester.pump();

        expect(_action('여행 관리'), findsNothing);
        expect(_action('여행 나가기'), findsOneWidget);
        expect(find.text('멤버 초대'), findsNothing);
        expect(find.text('여행 종료'), findsOneWidget);
        expect(await _expandedProblems(tester, _viewerIdentity, 1), isEmpty);
      },
    );
  });

  group('member summary title', () {
    for (final dark in [false, true]) {
      final theme = dark ? 'dark' : 'light';
      testWidgets('여행 멤버 is readable on the $theme card', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 260);
        addTearDown(tester.view.reset);
        final themeData = dark ? darkTheme : lightTheme;
        final colors = themeData.extension<AppColorsExtension>()!;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [currentUserProvider.overrideWith((ref) => _ownerUser)],
            child: RepaintBoundary(
              key: _surface,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: themeData,
                home: Scaffold(
                  body: Padding(
                    padding: AppSpacing.all16,
                    child: DashboardDdayHeader(workspace: _workspace()),
                  ),
                ),
              ),
            ),
          ),
        );

        final title = find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().startsWith('여행 멤버'),
        );
        final paragraph = tester.renderObject<RenderParagraph>(title);
        final origin = paragraph.localToGlobal(Offset.zero);
        final words = paragraph
            .getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: 5),
            )
            .map((box) => box.toRect().shift(origin))
            .reduce((a, b) => a.expandToInclude(b));
        final contrast = await _maxContrast(tester, words, colors.surface);
        _report({'member_title': theme, 'max_contrast': contrast});
        await _snap(tester, 'member-title-$theme');

        expect(contrast, greaterThanOrEqualTo(_readableContrast));
        expect(
          tester.widget<RichText>(title).text.style?.color,
          colors.textPrimary,
        );
      });
    }
  });

  group('header layout', () {
    for (final size in const [
      Size(320, 640),
      Size(360, 800),
      Size(390, 844),
      Size(768, 1024),
    ]) {
      for (final dark in [false, true]) {
        for (final identity in [_ownerIdentity, _viewerIdentity]) {
          for (final scale in [1.0, 1.35]) {
            final name = [
              size.width.toInt(),
              dark ? 'dark' : 'light',
              identity.role,
              'x$scale',
            ].join('-');
            Future<void> mount(WidgetTester tester) => _mountScreen(
              tester,
              size: size,
              dark: dark,
              identity: identity,
              textScale: scale,
            );

            testWidgets('expanded header shows the dates at $name', (
              tester,
            ) async {
              await mount(tester);
              await _snap(tester, '$name-home');

              expect(
                await _expandedProblems(tester, identity, scale, name: name),
                isEmpty,
              );
            });

            testWidgets('collapsed header keeps its controls at $name', (
              tester,
            ) async {
              await mount(tester);

              await _dragPage(tester, collapse: true);
              await _snap(tester, '$name-collapsed');
              expect(
                _collapsedProblems(tester, identity, scale, name: name),
                isEmpty,
              );

              await _dragPage(tester, collapse: false);
              expect(
                await _expandedProblems(tester, identity, scale),
                isEmpty,
                reason: 'scrolling back to the top brings the dates back',
              );
            });
          }
        }
      }
    }
  });
}

const _tabLabels = ['홈', '일정', '경비', '사진', '위시리스트'];

/// The shortest side a control may have and still be easy to hit.
const _touchTarget = 44.0;

/// What can go wrong with the header's buttons, tabs and text in any scroll
/// state: a layout error, a control that is squeezed, cut off or covered, or
/// text drawn at another size than the one the user asked for.
List<String> _controlProblems(
  WidgetTester tester,
  _Identity identity,
  double textScale,
) {
  final problems = <String>[];
  final error = tester.takeException();
  if (error != null) problems.add('exception: $error');

  final screen = (Offset.zero &
          tester.view.physicalSize / tester.view.devicePixelRatio)
      .inflate(0.01);
  final controls = {
    ..._actionRects(tester, identity),
    for (final label in _tabLabels) '$label tab': tester.getRect(_tab(label)),
  };
  for (final MapEntry(key: control, value: rect) in controls.entries) {
    if (rect.shortestSide < _touchTarget) {
      problems.add('$control $rect is smaller than a touch target');
    }
    if (!screen.contains(rect.topLeft) || !screen.contains(rect.bottomRight)) {
      problems.add('$control $rect leaves the screen');
    }
    for (final MapEntry(key: other, value: otherRect) in controls.entries) {
      if (control.compareTo(other) < 0 && _collide(rect, otherRect)) {
        problems.add('$control $rect overlaps $other $otherRect');
      }
    }
  }

  // Button labels stay on one line, whole. Tab labels may wrap inside their
  // equal share of the bar, but nothing may cover them.
  for (final label in ['멤버 권한 관리', identity.tripAction]) {
    final text = find.descendant(
      of: _action(label),
      matching: find.text(label),
    );
    if (label == '멤버 권한 관리' && text.evaluate().isEmpty) {
      final icon = find.descendant(
        of: _action(label),
        matching: find.byIcon(Icons.manage_accounts_outlined),
      );
      if (icon.hitTestable().evaluate().length != 1 ||
          find.byTooltip(label).evaluate().length != 1) {
        problems.add('$label icon or accessible name is missing');
      }
      continue;
    }
    if (!_isWhole(tester, text)) problems.add('$label label is cut');
    if (text.hitTestable().evaluate().isEmpty) {
      problems.add('$label label is covered');
    }
  }
  for (final label in _tabLabels) {
    if (_tabLabel(label).hitTestable().evaluate().isEmpty) {
      problems.add('$label tab label is covered');
    }
  }
  if (_action('뒤로가기').hitTestable().evaluate().isEmpty) {
    problems.add('뒤로가기 is covered');
  }

  // Enlarged text has to reach the screen enlarged: neither clamped back to
  // 1.0 nor shrunk by a transform to make it fit.
  final texts = find.descendant(
    of: find.byType(WorkspaceSliverHeader),
    matching: find.byType(Text),
  );
  for (final element in texts.evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    if (paragraph.size.isEmpty) continue;
    final painted = MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      Offset.zero & paragraph.size,
    );
    final zoom =
        paragraph.textScaler.scale(1) * painted.width / paragraph.size.width;
    if ((zoom - textScale).abs() > 0.001) {
      problems.add(
        '"${paragraph.text.toPlainText()}" is drawn at '
        'x${zoom.toStringAsFixed(3)}, not x$textScale',
      );
    }
  }
  return problems;
}

/// On top of [_controlProblems]: a status badge that collides with the
/// actions, or trip dates that are not there to be read.
Future<List<String>> _expandedProblems(
  WidgetTester tester,
  _Identity identity,
  double textScale, {
  String? name,
}) async {
  final problems = _controlProblems(tester, identity, textScale);
  final actions = _actionRects(tester, identity);

  final pill = tester.getRect(_statusPill());
  if (tester.view.physicalSize.width / tester.view.devicePixelRatio < 600) {
    final title = find.byWidgetPredicate(
      (w) => w is Text && w.data == '여행 1' && w.style?.fontSize == 24,
    );
    final left = tester.getTopLeft(title).dx;
    if ((pill.left - left).abs() > 0.01) {
      problems.add('badge ${pill.left} is not aligned to title $left');
    }
  }
  for (final MapEntry(key: label, value: action) in actions.entries) {
    // The badge sits flush beside the round back button by design; the
    // labelled actions need visible air around them.
    final reach = label == '뒤로가기' ? action : action.inflate(AppSpacing.s4);
    if (reach.overlaps(pill)) {
      problems.add('badge $pill touches $label $action');
    }
  }

  final dates = tester.getRect(_dates());
  final tabs = tester.getRect(find.byType(WorkspaceTabBar));
  if (dates.bottom > tabs.top) {
    problems.add('dates $dates run under the tab bar $tabs');
  }
  for (final MapEntry(key: label, value: action) in actions.entries) {
    if (_collide(dates, action)) {
      problems.add('dates $dates run under $label $action');
    }
  }
  if (!_isWhole(tester, _dates())) problems.add('dates are cut short');
  if (_dates().hitTestable().evaluate().isEmpty) {
    problems.add('dates $dates are covered');
  }
  // The dates are white on the dark cover: some of their pixels are light,
  // most are not. None means they are not painted, most means something
  // light is painted over them.
  final painted = await _luminances(tester, dates);
  final light =
      painted.isEmpty
          ? 0.0
          : painted.where((luminance) => luminance > 0.5).length /
              painted.length;
  if (light < 0.01 || light > 0.5) {
    problems.add(
      'dates $dates are not light text on the dark cover '
      '(${(light * 100).toStringAsFixed(1)}% light pixels)',
    );
  }

  if (name != null) {
    final label = tester.widget<Text>(
      find.descendant(of: _statusPill(), matching: find.byType(Text)),
    );
    _report({
      'layout': name,
      'state': 'expanded',
      'label': label.data,
      'badge': _ltrb(pill),
      for (final MapEntry(:key, :value) in actions.entries) key: _ltrb(value),
      'dates': _ltrb(dates),
      'dates_light': double.parse(light.toStringAsFixed(3)),
      'tabs': _ltrb(tabs),
      'tab_widths': _tabWidths(tester),
      'problems': problems,
    });
  }
  return problems;
}

/// On top of [_controlProblems]: expanded content that lingers in the pinned
/// header, or a pinned title that runs under the labelled actions.
List<String> _collapsedProblems(
  WidgetTester tester,
  _Identity identity,
  double textScale, {
  required String name,
}) {
  final problems = _controlProblems(tester, identity, textScale);
  final actions = _actionRects(tester, identity)..remove('뒤로가기');

  final fade = tester.widget<Opacity>(
    find.ancestor(of: _dates(), matching: find.byType(Opacity)).first,
  );
  if (fade.opacity != 0) {
    problems.add('the expanded dates linger at opacity ${fade.opacity}');
  }
  for (final line in ['2026-09-01 — 2026-09-02 • 여행 종료', '여행 1']) {
    final pinned = tester.getRect(
      find
          .descendant(
            of: find.byType(WorkspaceSliverHeader),
            matching: find.text(line),
          )
          .last,
    );
    for (final MapEntry(key: label, value: action) in actions.entries) {
      if (_collide(pinned, action)) {
        problems.add('pinned "$line" $pinned runs under $label $action');
      }
    }
  }

  _report({
    'layout': name,
    'state': 'collapsed',
    for (final MapEntry(:key, :value) in _actionRects(tester, identity).entries)
      key: _ltrb(value),
    'tabs': _ltrb(tester.getRect(find.byType(WorkspaceTabBar))),
    'tab_widths': _tabWidths(tester),
    'problems': problems,
  });
  return problems;
}

/// Drags the page with a finger: up until the header is pinned, or back down
/// until it is fully open.
Future<void> _dragPage(WidgetTester tester, {required bool collapse}) async {
  final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
  await tester.dragFrom(
    Offset(screen.width / 2, screen.height * 0.8),
    Offset(0, collapse ? -screen.height : 2 * screen.height),
  );
  await tester.pump();

  final outer =
      tester
          .state<NestedScrollViewState>(find.byType(NestedScrollView))
          .outerController
          .position;
  expect(
    outer.pixels,
    collapse ? outer.maxScrollExtent : 0,
    reason: 'the drag has to take the header all the way',
  );
}

Map<String, Rect> _actionRects(WidgetTester tester, _Identity identity) => {
  for (final label in ['뒤로가기', '멤버 권한 관리', identity.tripAction])
    label: tester.getRect(_action(label)),
};

List<double> _tabWidths(WidgetTester tester) => [
  for (final label in _tabLabels)
    double.parse(tester.getSize(_tab(label)).width.toStringAsFixed(1)),
];

/// More shared area than a rounding error.
bool _collide(Rect a, Rect b) {
  final shared = a.intersect(b);
  return shared.width > 0.01 && shared.height > 0.01;
}

/// Whether [text] sits whole on one line: neither wrapped nor cut off.
bool _isWhole(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(text);
  return paragraph.size.width >=
      paragraph.getMaxIntrinsicWidth(double.infinity) - 0.01;
}

List<double> _ltrb(Rect rect) => [
  for (final edge in [rect.left, rect.top, rect.right, rect.bottom])
    double.parse(edge.toStringAsFixed(1)),
];

void _report(Map<String, Object?> measurement) {
  if (_capture.isNotEmpty) debugPrint('LABELS ${jsonEncode(measurement)}');
}

Finder _action(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

/// The trip period line of the expanded header.
Finder _dates() => find.text('2026-09-01 — 2026-09-02');

Finder _tabLabel(String label) => find.descendant(
  of: find.byType(WorkspaceTabBar),
  matching: find.text(label),
);

/// The tappable area of one tab.
Finder _tab(String label) =>
    find
        .ancestor(of: _tabLabel(label), matching: find.byType(GestureDetector))
        .first;

/// The rounded status badge above the trip title.
Finder _statusPill() => find.descendant(
  of: find.byType(WorkspaceSliverHeader),
  matching: find.byWidgetPredicate((widget) {
    if (widget is! Container || widget.child is! Text) return false;
    final decoration = widget.decoration;
    return decoration is BoxDecoration && decoration.borderRadius != null;
  }),
);

Future<ui.Image> _render(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_surface),
  );
  return (await tester.runAsync(boundary.toImage))!;
}

Future<void> _snap(WidgetTester tester, String name) async {
  if (_capture.isEmpty) return;
  final image = await _render(tester);
  await tester.runAsync(() async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final folder = await Directory(_capture).create(recursive: true);
      await File(
        '${folder.path}/$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

/// Highest contrast any painted pixel inside [region] reaches against
/// [background]; 1.0 means nothing in the region can be told apart from it.
Future<double> _maxContrast(
  WidgetTester tester,
  Rect region,
  Color background,
) async {
  final backgroundLuminance = background.computeLuminance();
  var best = 1.0;
  for (final luminance in await _luminances(tester, region)) {
    final lighter = math.max(luminance, backgroundLuminance);
    final darker = math.min(luminance, backgroundLuminance);
    best = math.max(best, (lighter + 0.05) / (darker + 0.05));
  }
  return best;
}

/// Relative luminance of every pixel painted inside [region].
Future<List<double>> _luminances(WidgetTester tester, Rect region) async {
  final image = await _render(tester);
  final width = image.width;
  final height = image.height;
  final pixels = await tester.runAsync(() async {
    try {
      return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      image.dispose();
    }
  });
  return [
    for (
      var y = math.max(0, region.top.floor());
      y < math.min(height, region.bottom.ceil());
      y++
    )
      for (
        var x = math.max(0, region.left.floor());
        x < math.min(width, region.right.ceil());
        x++
      )
        Color.fromARGB(
          255,
          pixels!.getUint8((y * width + x) * 4),
          pixels.getUint8((y * width + x) * 4 + 1),
          pixels.getUint8((y * width + x) * 4 + 2),
        ).computeLuminance(),
  ];
}

Future<ProviderContainer> _mountScreen(
  WidgetTester tester, {
  TripWorkspace? workspace,
  _Identity identity = _ownerIdentity,
  Size size = const Size(390, 844),
  bool dark = false,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWith(
        (ref) => ref.watch(_identityProvider).user,
      ),
      currentWorkspaceViewerProvider.overrideWith(
        (ref) => ref.watch(_identityProvider).viewer,
      ),
      currentUserTripWorkspaceProvider.overrideWith(
        _FixtureWorkspaceViewModel.new,
      ),
      tripRepositoryProvider.overrideWithValue(_UnusedTripRepository()),
      tripDashboardViewModelProvider.overrideWith(
        _FixtureDashboardViewModel.new,
      ),
      scheduleSetupControllerProvider.overrideWith(_CompleteScheduleSetup.new),
      globalItineraryControllerProvider.overrideWith(
        _EmptyGlobalItineraryController.new,
      ),
    ],
  );
  addTearDown(container.dispose);
  container.read(_identityProvider.notifier).state = identity;
  if (workspace != null) {
    container.read(_workspaceProvider.notifier).state = workspace;
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: _surface,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? darkTheme : lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
          home: const TripWorkspaceScreen(tripId: _tripId),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

final _workspaceProvider = StateProvider<TripWorkspace>((ref) => _workspace());
final _identityProvider = StateProvider<_Identity>((ref) => _ownerIdentity);

class _FixtureWorkspaceViewModel extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      TripWorkspaceState.success(ref.watch(_workspaceProvider));

  @override
  Future<Result<TripWorkspace, Exception>> ensureHome() async =>
      Result.success(ref.read(_workspaceProvider));
}

class _FixtureDashboardViewModel extends TripDashboardViewModel {
  @override
  TripDashboardState build(String tripId) => const TripDashboardState(
    weatherLoading: false,
    cityName: '도쿄',
    currentTemp: 22,
    currentWeatherCode: 0,
    ratesLoading: false,
    destinationCurrenciesLoading: false,
    destinationCurrencies: ['JPY'],
    sourceCurrency: 'JPY',
    targetCurrency: 'JPY',
    userBaseCurrency: 'KRW',
    rates: {'KRW': 1, 'JPY': 0.1},
  );

  @override
  void initialize(TripWorkspace workspace) {}
}

class _CompleteScheduleSetup extends ScheduleSetupController {
  @override
  ScheduleSetupState build(String tripId) => const ScheduleSetupState(
    cityPeriodComplete: true,
    personalComplete: true,
  );
}

class _EmptyGlobalItineraryController extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) => const GlobalItineraryState();
}

class _UnusedTripRepository implements TripRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The trip T13 rendered in `13-ui`: over since 2026-09-02.
TripWorkspace _workspace({
  String start = '2026-09-01',
  String end = '2026-09-02',
}) => TripWorkspace(
  trip: Trip(
    id: _tripId,
    title: '여행 1',
    startDate: start,
    endDate: end,
    description: '',
    baseCurrency: 'KRW',
  ),
  members: const [
    TripMember(id: 'owner-1', name: '동행 1', role: 'owner', status: 'accepted'),
    TripMember(
      id: 'viewer-1',
      name: '동행 2',
      role: 'viewer',
      status: 'accepted',
    ),
  ],
  places: const [],
  schedules: const [],
  expenses: const [],
  photos: const [],
  scheduleVotes: const [],
  shoppingItems: const [],
);

typedef _Identity =
    ({
      User user,
      WorkspaceViewerIdentity viewer,
      String role,
      String tripAction,
    });

const _ownerUser = User(
  id: 'owner-1',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-01T00:00:00Z',
);

const _Identity _ownerIdentity = (
  user: _ownerUser,
  viewer: WorkspaceViewerIdentity(userId: 'owner-1', generation: 1),
  role: 'owner',
  tripAction: '여행 관리',
);

const _Identity _viewerIdentity = (
  user: User(
    id: 'viewer-1',
    appMetadata: <String, dynamic>{},
    userMetadata: <String, dynamic>{},
    aud: 'authenticated',
    createdAt: '2026-07-01T00:00:00Z',
  ),
  viewer: WorkspaceViewerIdentity(userId: 'viewer-1', generation: 2),
  role: 'viewer',
  tripAction: '여행 나가기',
);

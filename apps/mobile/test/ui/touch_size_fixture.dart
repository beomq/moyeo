import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import '../../tool/profile_support/fixture.dart';
import '../performance/preview_fixture.dart' show stripedJpeg;
import '../presentation/dashboard/home_phase_fixture.dart';

/// 보내는 요청을 모아 두고 답은 비워 주는 여행 서버.
class TouchServer extends HomeServer {
  TouchServer() {
    sl.registerSingleton<ImagePickerService>(picker);
  }

  final picker = TouchPicker();
  final writes = <String>[];

  /// 마지막으로 보낸 내용.
  Object? lastWrite;
  Completer<void>? holdWrite;
  Completer<void>? holdPhotos;
  List<Map<String, Object?>> photos = const [];
  List<Map<String, Object?>> votes = const [];

  /// 하나뿐인 경비를 붙일 일정.
  String? expenseSchedule;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final name = request.url.pathSegments.last;
    final rpc = request.url.path.contains('/rpc/');
    if (name == 'shopping_items' && request.method == 'GET') {
      return _reply(request, [
        for (final (index, title) in ['녹차 과자', '기념 엽서'].indexed)
          {
            'id': 'item-$index',
            'trip_id': profileTrip,
            'name': title,
            'category': 'gift',
            'currency': 'KRW',
            'is_purchased': index == 1,
            'created_by': profileViewer,
            'created_at': stamp,
            'updated_at': stamp,
          },
      ]);
    }
    if (name == 'photos' && request.method == 'GET' && photos.isNotEmpty) {
      calls.update(name, (count) => count + 1, ifAbsent: () => 1);
      await holdPhotos?.future;
      final page = request.url.queryParameters;
      return _reply(
        request,
        photos
            .skip(int.parse(page['offset'] ?? '0'))
            .take(int.parse(page['limit'] ?? '1000'))
            .toList(),
      );
    }
    if (name == 'schedule_votes' && request.method == 'GET') {
      calls.update(name, (count) => count + 1, ifAbsent: () => 1);
      return _reply(request, votes);
    }
    if (name == 'trip_expense_page' && expenseSchedule != null) {
      final answer = await super.send(request);
      final page = jsonDecode(await answer.stream.bytesToString()) as Map;
      for (final row in page['rows'] as List) {
        (row as Map)['schedule_id'] = expenseSchedule;
      }
      return _reply(request, page);
    }
    if (name == 'currency_catalog') {
      return _reply(request, [
        for (final code in ['KRW', 'JPY'])
          {'code': code, 'exponent': 0, 'active': true},
      ]);
    }
    final write =
        rpc
            ? name == 'move_trip_schedule' || name.contains('visit')
            : request.method != 'GET' && request.url.host == 'profile.invalid';
    if (!write) return super.send(request);
    writes.add(name);
    if (request case http.Request(:final body) when body.isNotEmpty) {
      lastWrite = jsonDecode(body);
    }
    await holdWrite?.future;
    return _reply(request, const []);
  }

  http.StreamedResponse _reply(http.BaseRequest request, Object body) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
        request: request,
      );
}

class TouchPicker extends Fake implements ImagePickerService {
  int opened = 0;
  File? file;
  List<File> files = const [];

  @override
  Future<File?> pickFromGallery({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  }) async {
    opened++;
    return file;
  }

  @override
  Future<List<File>> pickMultiImage({int? imageQuality}) async {
    opened++;
    return files;
  }
}

class _Router extends Fake implements GoRouter {
  final opened = <String>[];

  @override
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async {
    opened.add(location);
    return null;
  }
}

/// [scheduleId]에 붙은 사진 [count]장. 작은 그림은 small-0.jpg부터, 큰 그림은
/// large-0.jpg부터 이름으로 가린다.
List<Map<String, Object?>> schedulePhotos(
  int count, {
  String scheduleId = 'visit-1',
}) {
  final folder = Directory.systemTemp.createTempSync('schedule-photos');
  addTearDown(() => folder.deleteSync(recursive: true));
  String picture(String name) {
    final file = File('${folder.path}/$name.jpg')
      ..writeAsBytesSync(stripedJpeg(64, 48));
    return 'file://${file.path}';
  }

  return [
    for (var index = 0; index < count; index++)
      {
        'id': 'photo-$index',
        'trip_id': profileTrip,
        'schedule_id': scheduleId,
        'original_url': '',
        'compressed_url': picture('large-$index'),
        'thumbnail_url': picture('small-$index'),
        'uploaded_by': profileViewer,
        'uploaded_at': stamp,
        'created_at': stamp,
        'taken_at': stamp,
        'lat': null,
        'lng': null,
      },
  ];
}

/// 보이는 버튼 [box]의 가운데를 지키는, 눌려야 하는 최소 범위.
Rect reach(Rect box) => Rect.fromCenter(
  center: box.center,
  width: max(box.width, 44),
  height: max(box.height, 44),
);

/// 글이나 그림을 담아 손을 받는 버튼.
Finder button(Finder content) =>
    find.ancestor(of: content, matching: find.byType(GestureDetector)).first;

class TouchApp {
  TouchApp(this.tester, this.server, this.size, this.scale);

  final WidgetTester tester;
  final TouchServer server;
  final Size size;
  final double scale;
  final _router = _Router();
  bool dark = false;

  List<String> get openedPages => _router.opened;

  Future<void> open({
    Widget home = const TripWorkspaceScreen(tripId: profileTrip),
    List<Override> overrides = const [],
    bool settle = true,
  }) => openHome(
    tester,
    server,
    size: size,
    scale: scale,
    dark: dark,
    settle: settle,
    home: InheritedGoRouter(goRouter: _router, child: home),
    overrides: overrides,
  );

  Future<void> tab(String name) => press(
    tester.getCenter(
      find.descendant(
        of: find.byType(WorkspaceTabBar),
        matching: find.text(name),
      ),
    ),
  );

  /// [finder]를 화면 가운데쯤으로 옮긴다. 접히는 머리글이 있는 여행 화면에서는
  /// ensureVisible이 엉뚱한 곳으로 가서 가로줄에만 쓰고 세로는 손으로 민다.
  Future<void> show(Finder finder) async {
    for (var tries = 0; tries < 4 && !_built(finder); tries++) {
      await tester.dragFrom(
        Offset(size.width * .4, size.height * .8),
        Offset(0, -size.height * .3),
      );
      await tester.pumpAndSettle();
    }
    final element = tester.element(finder);
    final list = Scrollable.maybeOf(element);
    if (find
        .ancestor(of: finder, matching: find.byType(NestedScrollView))
        .evaluate()
        .isEmpty) {
      await Scrollable.ensureVisible(element, alignment: .5);
    } else if (list?.position.axis == Axis.horizontal) {
      await list!.position.ensureVisible(element.renderObject!, alignment: .5);
    }
    await tester.pumpAndSettle();
    for (var tries = 0; tries < 4; tries++) {
      final y = tester.getCenter(finder).dy;
      if (y > size.height * .4 && y < size.height * .75) return;
      await tester.dragFrom(
        Offset(size.width * .4, size.height * .6),
        Offset(0, size.height * .55 - y),
      );
      await tester.pumpAndSettle();
      if (tester.getCenter(finder).dy == y) return;
    }
  }

  /// 목록이 아직 만들지 않은 칸이면 .first가 없다고 던진다.
  static bool _built(Finder finder) {
    try {
      return finder.evaluate().isNotEmpty;
    } on StateError {
      return false;
    }
  }

  Future<void> press(Offset point) async {
    await tester.tapAt(point);
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder finder) async {
    await show(finder);
    await press(tester.getCenter(finder));
  }

  Future<void> back() async {
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
  }

  /// [box] 둘레 44×44의 네 변 바로 안쪽을 한 번씩 누르고 그때마다 [check]한다.
  Future<void> edges(
    Finder box,
    FutureOr<void> Function(String side) check, {
    Rect Function(Rect box) area = reach,
  }) async {
    for (final side in ['왼쪽', '오른쪽', '위', '아래']) {
      await show(box);
      await press(_edge(area(tester.getRect(box)), side));
      await check('$box $side 끝');
    }
  }

  static Offset _edge(Rect area, String side) => switch (side) {
    '왼쪽' => Offset(area.left + 1, area.center.dy),
    '오른쪽' => Offset(area.right - 1, area.center.dy),
    '위' => Offset(area.center.dx, area.top + 1),
    _ => Offset(area.center.dx, area.bottom - 1),
  };

  /// [opener]가 연 창을 닫기 버튼의 네 변에서 한 번씩 닫는다.
  Future<void> closeEdges(
    Future<void> Function() opener, {
    Type window = Dialog,
  }) async {
    for (final side in ['왼쪽', '오른쪽', '위', '아래']) {
      await opener();
      expect(find.byType(window), findsOneWidget);
      final close = find.descendant(
        of: find.byType(window),
        matching: find.byIcon(Icons.close),
      );
      final point = _edge(reach(tester.getRect(close.first)), side);
      // 창 밖을 눌러 닫힌 것을 닫기 버튼으로 세지 않는다.
      final surface = find.descendant(
        of: find.byType(window),
        matching: find.byType(Material),
      );
      expect(tester.getRect(surface.first).contains(point), isTrue);
      await press(point);
      expect(find.byType(window), findsNothing, reason: '$window 닫기 $side 끝');
      expect(find.byType(InheritedGoRouter), findsOneWidget);
    }
  }
}

void touchTest(
  String name,
  Future<void> Function(WidgetTester tester, TouchApp app) body, {
  List<Size> sizes = const [Size(320, 568), Size(390, 844), duo],
  List<double> scales = const [1.0, 1.2],
}) {
  for (final size in sizes) {
    for (final scale in scales) {
      testWidgets('$name · 폭 ${size.width.toInt()} 글자 $scale', (tester) async {
        final server = (await tester.runAsync(() async => TouchServer()))!;
        addTearDown(server.dispose);
        await http.runWithClient(
          () => body(tester, TouchApp(tester, server, size, scale)),
          () => server,
        );
        expect(server.rejected, 0);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

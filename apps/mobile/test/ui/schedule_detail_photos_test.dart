import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/schedule/widgets/photo_upload_section.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../support/golden_fonts.dart';
import 'touch_size_fixture.dart';

/// 화면 밖에서 미리 만들어 두는 거리.
const _ahead = 250;

class _HeldUploads extends TripRepository {
  _HeldUploads()
    : super(
        client: sl<SupabaseClient>(),
        currentUserIdReader: () => profileViewer,
      );

  final done = Completer<void>();

  @override
  Future<Result<Photo, Exception>> uploadPhoto({
    required String tripId,
    required File file,
    String? scheduleId,
  }) async {
    await done.future;
    return Result.success(
      Photo(
        id: 'new',
        tripId: tripId,
        storagePath: '',
        uploadedBy: profileViewer,
        uploadedAt: stamp,
        lat: null,
        lng: null,
        takenAt: null,
        displayUrl: '',
        thumbnailUrl: '',
      ),
    );
  }
}

Finder _picture(String name) => find.byWidgetPredicate(
  (widget) => widget is AppNetworkImage && widget.imageUrl.contains(name),
  skipOffstage: false,
);

final _add = find.descendant(
  of: find.byType(PhotoUploadSection, skipOffstage: false),
  matching: find.text('+ 추가', skipOffstage: false),
  skipOffstage: false,
);

Finder _tile(int index) => _picture('/small-$index.jpg');

extension on TouchApp {
  ScrollPosition get position =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;

  Future<void> openPhotos(int count) async {
    server
      ..schedules = [visit(1, '09:30', '우에노 공원')]
      ..photos = schedulePhotos(count);
    await open(
      settle: false,
      home: const TripScheduleDetailScreen(
        tripId: profileTrip,
        scheduleId: 'visit-1',
      ),
    );
    final title = find.text('일정 사진첩', skipOffstage: false);
    await until(() => title.evaluate().isNotEmpty);
  }

  /// 긴 답은 다른 아이솔레이트에서 풀려서 실제 시간이 흘러야 도착한다.
  Future<void> until(bool Function() arrived, {bool settle = true}) async {
    for (var turn = 0; turn < 500 && !arrived(); turn++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(arrived(), isTrue);
    if (settle) await tester.pumpAndSettle();
  }

  /// [step]씩 손으로 밀어 더 움직이지 않는 곳까지 간다.
  Future<void> scrollTo(double step) async {
    for (var turn = 0; turn < 100; turn++) {
      final before = position.pixels;
      await tester.dragFrom(
        Offset(size.width / 3, size.height / 2),
        Offset(0, step),
      );
      do {
        await tester.pump(const Duration(milliseconds: 50));
      } while (position.isScrollingNotifier.value);
      if (position.pixels == before) return;
    }
    fail('끝에 닿지 않는다');
  }

  Future<void> bottom() => scrollTo(-size.height * .45);

  Future<void> top() => scrollTo(size.height * .45);

  /// 만들어진 칸의 번호. 모두 화면에서 [_ahead] 안쪽에 있어야 한다. 격자가 그보다
  /// 멀면 플러터는 높이를 재려고 첫 칸 하나만 만든다.
  List<int> built() {
    final tiles = _picture('/small-').evaluate().toList();
    for (final tile in tiles.length > 1 ? tiles : const <Element>[]) {
      final box = tile.renderObject! as RenderBox;
      final top = box.localToGlobal(Offset.zero).dy;
      expect(top, lessThan(size.height + _ahead));
      expect(top + box.size.height, greaterThan(-_ahead));
    }
    final number = RegExp(r'small-(\d+)');
    return [
      for (final tile in tiles)
        int.parse(
          number
              .firstMatch((tile.widget as AppNetworkImage).imageUrl)!
              .group(1)!,
        ),
    ];
  }

  Future<void> refreshPhotos({bool settle = true}) async {
    var read = false;
    unawaited(
      ProviderScope.containerOf(
            tester.element(find.byType(TripScheduleDetailScreen)),
          )
          .read(currentUserTripWorkspaceProvider(profileTrip).notifier)
          .refreshSections({WorkspaceSection.photos})
          .whenComplete(() => read = true),
    );
    await until(() => read, settle: settle);
  }
}

void main() {
  setUpAll(loadGoldenFonts);

  touchTest('사진 100장은 화면 가까이 온 줄만 만들고 처음과 끝에 모두 닿는다', (tester, app) async {
    await app.openPhotos(100);
    final first = app.built();
    expect(first.length, lessThan(100));
    expect(first, [for (var i = 0; i < first.length; i++) i]);

    await app.bottom();
    final last = app.built();
    expect(last.length, lessThan(100));
    expect(last.reduce(max), 99);
    expect(last, isNot(contains(0)));
    final screen = Offset.zero & app.size;
    expect(screen.contains(tester.getCenter(_tile(99))), isTrue);

    await app.press(tester.getCenter(_tile(99)));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(_picture('/large-99.jpg'), findsOneWidget);
    await app.back();

    await app.top();
    expect(app.position.pixels, 0);
    expect(app.built(), first);
  });

  touchTest('사진을 지우면 끝에서는 새 끝으로, 위쪽에서는 보던 자리에 남는다', (tester, app) async {
    await app.openPhotos(24);
    await app.bottom();
    final end = app.position.pixels;
    app.server.photos = app.server.photos.sublist(0, 18);
    await app.refreshPhotos();
    expect(_tile(18), findsNothing);
    expect(app.position.pixels, lessThan(end));
    expect(app.position.pixels, app.position.maxScrollExtent);
    expect(
      (Offset.zero & app.size).contains(tester.getCenter(_tile(17))),
      isTrue,
    );

    await app.top();
    await app.show(_tile(0));
    final pixels = app.position.pixels;
    final place = tester.getRect(_tile(0));
    app.server.photos = app.server.photos.sublist(0, 15);
    await app.refreshPhotos();
    expect(app.position.pixels, pixels);
    expect(tester.getRect(_tile(0)), place);
  });

  touchTest('올리는 동안 끝까지 내렸다 올라와도 진행 표시가 그대로 있다', (tester, app) async {
    final uploads = _HeldUploads();
    sl
      ..unregister<TripRepository>()
      ..registerSingleton<TripRepository>(uploads);
    await app.openPhotos(24);
    app.server.picker.files = [File('new.jpg')];
    final add = button(_add);
    await app.show(add);
    await tester.tapAt(tester.getCenter(add));
    await tester.pump();
    await tester.pump();
    final progress = find.text('1 / 1 이미지 변환 및 업로드 중...', skipOffstage: false);
    expect(progress, findsOneWidget);

    await app.bottom();
    expect(_tile(23), findsOneWidget);
    await app.top();
    expect(progress, findsOneWidget);
    expect(app.server.picker.opened, 1);

    final asked = app.server.calls['photos']!;
    app.server
      ..photos = schedulePhotos(25)
      ..holdPhotos = Completer<void>();
    uploads.done.complete();
    await app.until(() => app.server.calls['photos']! > asked, settle: false);
    // 새 목록을 읽는 동안에도 보던 사진과 진행 표시가 그대로 있다.
    expect(progress, findsOneWidget);
    expect(_tile(0), findsOneWidget);
    app.server.holdPhotos!.complete();
    await app.until(() => progress.evaluate().isEmpty);
    expect(find.text('사진이 성공적으로 업로드되었습니다.'), findsOneWidget);
    await app.bottom();
    expect(_tile(24), findsOneWidget);
  });

  touchTest('사진이 없던 일정에 올리는 중 사진이 들어와도 끝까지 올린다', (tester, app) async {
    final uploads = _HeldUploads();
    sl
      ..unregister<TripRepository>()
      ..registerSingleton<TripRepository>(uploads);
    await app.openPhotos(0);
    app.server.picker.files = [File('new.jpg')];
    final add = button(_add);
    await app.show(add);
    await tester.tapAt(tester.getCenter(add));
    await tester.pump();
    await tester.pump();

    app.server.photos = schedulePhotos(1);
    await app.refreshPhotos(settle: false);
    await tester.pump();
    expect(_tile(0), findsOneWidget);
    final progress = find.text('1 / 1 이미지 변환 및 업로드 중...', skipOffstage: false);
    expect(progress, findsOneWidget);

    app.server.photos = schedulePhotos(2);
    uploads.done.complete();
    await app.until(() => progress.evaluate().isEmpty);
    expect(find.text('사진이 성공적으로 업로드되었습니다.'), findsOneWidget);
    expect(_tile(1), findsOneWidget);
  });
}

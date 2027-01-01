import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/global_itinerary/screens/partial_attendance_screen.dart';
import 'package:moyeo/presentation/profile/widgets/profile_info_card.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_photo_grid.dart';
import 'package:moyeo/presentation/workspace/screens/member_management_screen.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../support/golden_fonts.dart';
import 'touch_size_fixture.dart';

const _raw = 'new row violates row-level security policy';

/// [refused]에 적힌 요청만 실제 서버처럼 적힌 오류로 거절한다.
class _RefusingServer extends TouchServer {
  _RefusingServer() {
    schedules = [visit(1, '09:30', '아침 식사', place: 'cafe')];
    sl
      ..unregister<TripRepository>()
      ..registerSingleton<TripRepository>(_RefusedUploads(this))
      ..unregister<ImagePickerService>()
      ..registerSingleton<ImagePickerService>(_Picker(this));
  }

  /// `GET place_ratings`처럼 방법과 이름을 함께 적고 서버가 보내는 오류를 붙인다.
  Map<String, String> refused = const {};
  final photoAttempts = <String>[];
  int picks = 0;
  bool retry = false;
  Completer<void>? second;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final name = request.url.pathSegments.last;
    final error = refused['${request.method} $name'];
    if (error == null && name != 'place_ratings') return super.send(request);
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          error == null ? '[]' : '{"code": "P0001", "message": "$error"}',
        ),
      ),
      error == null ? 200 : 403,
      headers: const {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );
  }
}

class _Picker extends Fake implements ImagePickerService {
  _Picker(this.server);

  final _RefusingServer server;

  @override
  Future<File?> pickSingleImage(
    ImageSource source, {
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  }) async {
    if (server.refused.containsKey('앨범')) {
      throw PlatformException(code: 'photo_access_denied', message: _raw);
    }
    return File('photo.jpg');
  }

  @override
  Future<List<File>> pickMultiImage({int? imageQuality}) async {
    server.picks++;
    return [for (final name in ['first', 'second', 'third']) File('$name.jpg')];
  }
}

class _RefusedUploads extends TripRepository {
  _RefusedUploads(this.server)
    : super(
        client: sl<SupabaseClient>(),
        currentUserIdReader: () => profileViewer,
      );

  final _RefusingServer server;

  @override
  Future<Result<Photo, Exception>> uploadPhoto({
    required String tripId,
    required File file,
    String? scheduleId,
  }) async {
    server.photoAttempts.add(file.path);
    if (file.path == 'second.jpg') await server.second?.future;
    if ((!server.retry && file.path != 'first.jpg') || server.refused.containsKey('첫 사진')) {
      return Result.failure(Exception('스토리지 파일 업로드 실패: $_raw'));
    }
    if (scheduleId != null) server.photos = schedulePhotos(server.photos.length + 1);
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

typedef _Case =
    ({
      Widget home,
      Map<String, String> refused,
      Future<void> Function(WidgetTester tester, TouchApp app) act,
      String notice,
    });

const _detail = TripScheduleDetailScreen(
  tripId: profileTrip,
  scheduleId: 'visit-1',
);

Future<void> _addTripPhoto(WidgetTester tester, TouchApp app) async {
  await app.tab('사진');
  await app.press(tester.getCenter(find.text('사진 추가')));
  await app.press(tester.getCenter(find.text('앨범에서 선택하기')));
}

Future<void> _addSchedulePhotos(WidgetTester tester, TouchApp app) =>
    app.tap(find.text('+ 추가', skipOffstage: false).last);

Future<void> _handOver(WidgetTester tester, TouchApp app) async {
  await app.tap(
    find.byKey(
      const Key('manage-00000000-0000-4000-8000-000000000003'),
      skipOffstage: false,
    ),
  );
  await app.press(tester.getCenter(find.text('여행장 넘기기')));
  await app.press(tester.getCenter(find.text('넘기기')));
}

final _cases = <String, _Case>{
  '일정 삭제': (
    home: _detail,
    refused: {'DELETE schedules': _raw},
    act: (tester, app) async {
      await app.press(
        tester.getCenter(find.byIcon(Icons.delete_outline_rounded).first),
      );
      await app.press(tester.getCenter(find.text('삭제').last));
    },
    notice: '일정을 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.',
  ),
  '평점 읽기': (
    home: _detail,
    refused: {'GET place_ratings': _raw},
    act:
        (tester, app) =>
            app.show(find.textContaining('평점을 불러오', skipOffstage: false)),
    notice: '평점을 불러오지 못했어요.',
  ),
  '평점 저장': (
    home: _detail,
    refused: {'POST place_ratings': _raw},
    act:
        (tester, app) => app.tap(
          find.byIcon(Icons.star_border_rounded, skipOffstage: false).at(3),
        ),
    notice: '평점을 저장하지 못했어요. 잠시 후 다시 시도해 주세요.',
  ),
  '링크 추가': (
    home: _detail,
    refused: {'PATCH schedules': _raw},
    act: (tester, app) async {
      await app.tap(find.text('+ 추가', skipOffstage: false).first);
      await tester.enterText(
        find.byType(TextField).first,
        'https://youtu.be/moyeo',
      );
      await tester.pumpAndSettle();
      await app.press(tester.getCenter(find.text('추가 완료')));
    },
    notice: '링크를 추가하지 못했어요. 잠시 후 다시 시도해 주세요.',
  ),
  '일정 사진': (
    home: _detail,
    refused: {'첫 사진': _raw},
    act: _addSchedulePhotos,
    notice: '사진을 올리지 못했어요. 잠시 후 다시 시도해 주세요.',
  ),
  '일정 사진 일부': (
    home: _detail,
    refused: const {},
    act: _addSchedulePhotos,
    notice: '사진 3장 가운데 1장을 올렸어요. 나머지만 다시 올려 주세요.',
  ),
  '여행 사진': (
    home: const TripWorkspaceScreen(tripId: profileTrip),
    refused: const {},
    act: _addTripPhoto,
    notice: '사진을 올리지 못했어요. 잠시 후 다시 시도해 주세요.',
  ),
  '앨범 권한': (
    home: const TripWorkspaceScreen(tripId: profileTrip),
    refused: {'앨범': _raw},
    act: _addTripPhoto,
    notice: '사진을 추가하지 못했어요. 카메라와 사진 접근을 허용했는지 확인하고 다시 시도해 주세요.',
  ),
  '장소 검색': (
    home: const TripWorkspaceScreen(tripId: profileTrip),
    refused: {'POST google-places': _raw},
    act: (tester, app) async {
      await app.tab('일정');
      await app.press(tester.getCenter(find.text('일정 추가')));
      await tester.enterText(find.byType(TextField).at(1), '온천');
      await app.press(tester.getCenter(find.text('검색')));
    },
    notice: '장소를 검색하지 못했어요. 잠시 후 다시 시도해 주세요.',
  ),
  '내 여행 날짜 읽기': (
    home: const PartialAttendanceScreen(tripId: profileTrip),
    refused: {'GET trip_stops': _raw},
    act: (tester, app) async {},
    notice: '내 여행 날짜를 불러오지 못했어요.',
  ),
  '멤버 읽기': (
    home: const MemberManagementScreen(tripId: profileTrip),
    refused: {'GET trips': _raw},
    act: (tester, app) async {},
    notice: '멤버 정보를 불러오지 못했어요.\n뒤로 갔다가 다시 열어 주세요.',
  ),
  '여행장 넘기기': (
    home: const MemberManagementScreen(tripId: profileTrip),
    refused: {'POST transfer_trip_ownership': _raw},
    act: _handOver,
    notice: '여행장을 넘기지 못했어요. 잠시 후 다시 시도해 주세요.',
  ),
  '여행장이 아닐 때 넘기기': (
    home: const MemberManagementScreen(tripId: profileTrip),
    refused: {'POST transfer_trip_ownership': 'trip_owner_required'},
    act: _handOver,
    notice: '여행장을 넘기지 못했어요. 여행장만 넘길 수 있어요.',
  ),
  '프로필 저장': (
    home: const Scaffold(
      body: SingleChildScrollView(
        child: ProfileInfoCard(
          profile: UserProfile(
            id: profileViewer,
            email: 'me@example.invalid',
            name: '하늘',
            createdAt: stamp,
          ),
          activeTripBadge: '여행 중',
        ),
      ),
    ),
    refused: {'PATCH profiles': _raw},
    act: (tester, app) async {
      await tester.enterText(find.byType(TextField), '바다');
      await tester.pumpAndSettle();
      await app.tap(find.text('프로필 변경 내역 저장'));
    },
    notice: '프로필을 저장하지 못했어요. 잠시 후 다시 시도해 주세요.',
  ),
};

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('다시 로그인하면 앞 세션의 남은 사진이나 알림을 보이지 않는다', (tester) async {
    final server = (await tester.runAsync(() async => _RefusingServer()))!;
    addTearDown(server.dispose);
    await http.runWithClient(() async {
      final viewer = StateProvider((_) =>
          const WorkspaceViewerIdentity(userId: profileViewer, generation: 1));
      await openHome(tester, server, size: const Size(390, 844),
        home: _detail, viewer: viewer,
      );
      final scope = ProviderScope.containerOf(tester.element(find.byWidget(_detail)));
      server.second = Completer<void>();
      final add = find.text('+ 추가', skipOffstage: false).last;
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pump();
      await tester.pump();
      expect(server.photoAttempts, ['first.jpg', 'second.jpg']);
      scope.read(viewer.notifier).state =
          const WorkspaceViewerIdentity(userId: profileViewer, generation: 2);
      await tester.pump();
      server.second!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('다시 올리기'), findsNothing);
      expect(server.photoAttempts, ['first.jpg', 'second.jpg']);
    }, () => server);
  });

  for (final away in [false, true]) {
    testWidgets('일정 사진 일부 성공만 반영하고 나머지만 다시 보낸다: 화면 이탈 $away', (tester) async {
      final server = (await tester.runAsync(() async => _RefusingServer()))!;
      addTearDown(server.dispose);
      await http.runWithClient(() async {
        await openHome(tester, server, size: const Size(390, 844),
            home: const Scaffold(body: Text('여행 홈')));
        final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
        Future<void> detail() async {
          unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => _detail)));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('일정 사진첩', skipOffstage: false));
          await tester.pumpAndSettle();
        }
        await detail();
        final reads = server.calls['photos']!;
        server.second = Completer<void>();
        final add = find.text('+ 추가', skipOffstage: false).last;
        await tester.ensureVisible(add);
        await tester.pumpAndSettle();
        await tester.tap(add);
        await tester.pump();
        await tester.pump();
        expect(server.photoAttempts, ['first.jpg', 'second.jpg']);
        if (away) {
          nav.pop();
          await tester.pumpAndSettle();
        }
        server.second!.complete();
        await tester.pumpAndSettle();
        if (away) {
          expect(find.textContaining('1장을 올렸어요'), findsOneWidget);
          await detail();
        }
        await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -560));
        await tester.pumpAndSettle();
        expect(server.calls['photos'], greaterThan(reads));
        List<Photo> visible() => tester.widget<SchedulePhotoGrid>(
            find.byType(SchedulePhotoGrid)).photos;
        expect(visible(), hasLength(1));
        server.retry = true;
        await tester.tap(find.text('남은 2장 다시 올리기'));
        await tester.pumpAndSettle();
        expect(server.photoAttempts, ['first.jpg', 'second.jpg', 'second.jpg', 'third.jpg']);
        expect(server.picks, 1);
        expect(visible(), hasLength(3));
        expect(find.text('남은 2장 다시 올리기'), findsNothing);
      }, () => server);
    });
  }

  for (final MapEntry(key: name, value: example) in _cases.entries) {
    testWidgets('$name 실패 안내에 서버 오류 원문이 나오지 않는다', (tester) async {
      final server = (await tester.runAsync(() async => _RefusingServer()))!;
      addTearDown(server.dispose);
      await http.runWithClient(() async {
        final app = TouchApp(tester, server, const Size(320, 568), 1.2);
        server.refused = example.refused;
        await app.open(home: example.home);
        await example.act(tester, app);
        await tester.pumpAndSettle();
        expect(find.text(example.notice), findsOneWidget);
        expect(find.textContaining(RegExp('Exception|$_raw')), findsNothing);
      }, () => server);
      expect(tester.takeException(), isNull);
    });
  }
}

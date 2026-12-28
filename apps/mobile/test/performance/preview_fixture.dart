import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/photos/screens/trip_photos_tab.dart';
import 'package:moyeo/presentation/profile/widgets/profile_info_card.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_form_dialog.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../presentation/global_trip/fake_global_trip_gateway.dart';

// Baseline grayscale JPEG. Each 8x8 block is one byte: DC code 0, six
// amplitude bits (+48 or -48), then end-of-block 0. No camera data.
Uint8List stripedJpeg(int width, int height, {bool rotate = false}) {
  final blocks = (width ~/ 8) * (height ~/ 8);
  final jpeg = BytesBuilder()..add([0xff, 0xd8]);
  if (rotate) {
    jpeg
      ..add([0xff, 0xe1, 0, 34, ...'Exif'.codeUnits, 0, 0])
      ..add([73, 73, 42, 0, 8, 0, 0, 0, 1, 0])
      ..add([18, 1, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0]);
  }
  jpeg
    ..add([0xff, 0xdb, 0, 67, 0, ...List.filled(64, 8)])
    ..add([0xff, 0xc0, 0, 11, 8])
    ..add([height >> 8, height & 255, width >> 8, width & 255, 1, 1, 17, 0])
    ..add([0xff, 0xc4, 0, 38])
    ..add([0, 1, ...List.filled(15, 0), 6])
    ..add([16, 1, ...List.filled(15, 0), 0])
    ..add([0xff, 0xda, 0, 8, 1, 1, 0, 0, 63, 0])
    ..add(List.generate(blocks, (i) => i.isEven ? 96 : 30))
    ..add([0xff, 0xd9]);
  return jpeg.takeBytes();
}

const _trip = TripWorkspace(
  trip: Trip(
    id: 'trip',
    title: '서울 여행',
    startDate: '2026-11-01',
    endDate: '2026-11-04',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'me', name: '여행자', role: 'owner', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

class _Workspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_trip);

  @override
  Future<Result<TripWorkspace, Exception>> ensurePhotos() async =>
      const Result.success(_trip);
}

class _Upload extends Fake implements TripRepository {
  final pending = Completer<Result<Photo, Exception>>();
  final paths = <String>[];

  @override
  Future<Result<Photo, Exception>> uploadPhoto({
    required String tripId,
    required File file,
    String? scheduleId,
  }) {
    paths.add(file.path);
    return pending.future;
  }
}

class _Picker extends ImagePickerService {
  _Picker(this.path) : super(ImagePicker());
  final String path;

  @override
  Future<File> pickSingleImage(
    ImageSource source, {
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  }) async => File(path);
}

enum Preview { cover, shopping, avatar, grid }

Future<void> openPreview(
  WidgetTester tester,
  Preview preview,
  File file, {
  Size size = const Size(390, 844),
  bool dark = false,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = size * 3;
  final upload = _Upload();
  sl.registerSingleton<ImagePickerService>(_Picker(file.path));
  sl.registerSingleton<TripRepository>(upload);
  addTearDown(() async {
    upload.pending.complete(Result.failure(Exception('closed')));
    await sl.unregister<TripRepository>();
    await sl.unregister<ImagePickerService>();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final body = switch (preview) {
    Preview.cover => Consumer(
      builder:
          (context, ref, _) => TextButton(
            onPressed:
                () => showWorkspaceSettingsDialog(context, ref, _trip, true),
            child: const Text('설정'),
          ),
    ),
    Preview.shopping => ShoppingFormDialog(
      tripBaseCurrency: 'KRW',
      categories: const ['기타'],
      onSave: (_, _, _, _, _, _) {},
    ),
    Preview.avatar => const ProfileInfoCard(
      profile: UserProfile(
        id: 'me',
        email: 'trip@example.invalid',
        name: '여행자',
        createdAt: '2026-11-01',
      ),
      activeTripBadge: '여행 중',
    ),
    Preview.grid => const TripPhotosTab(workspace: _trip),
  };
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('screen'),
      child: ProviderScope(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
          currentUserProvider.overrideWithValue(
            const User(
              id: 'me',
              appMetadata: {},
              userMetadata: {},
              aud: '',
              createdAt: '',
            ),
          ),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'me', generation: 1),
          ),
          currentUserTripWorkspaceProvider.overrideWith(_Workspace.new),
          workspaceReadStatusProvider.overrideWith(
            (_, _) =>
                const WorkspaceReadStatus(loaded: {WorkspaceSection.photos}),
          ),
        ],
        child: MaterialApp(
          theme: dark ? darkTheme : lightTheme,
          home: Scaffold(body: body),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (preview == Preview.cover) {
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('파일 선택'));
  }
  if (preview == Preview.grid) {
    await tester.tap(find.byIcon(Icons.add_a_photo));
    await tester.pumpAndSettle();
  }
  if (preview == Preview.avatar) {
    await tester.tap(find.byIcon(Icons.camera_alt));
    await tester.pumpAndSettle();
  }
  await tester.tap(
    find.text(switch (preview) {
      Preview.cover => '파일 선택',
      Preview.shopping => '갤러리',
      Preview.avatar => '앨범에서 선택',
      Preview.grid => '앨범에서 선택하기',
    }),
  );
  await tester.pump();
  if (preview == Preview.grid) expect(upload.paths, [file.path]);
}

Future<Size> decodedSize(WidgetTester tester, Preview preview) async {
  final provider =
      preview == Preview.avatar
          ? tester
              .widget<CircleAvatar>(find.byType(CircleAvatar))
              .backgroundImage!
          : tester.widget<Image>(find.byType(Image)).image;
  final stream = provider.resolve(ImageConfiguration.empty);
  Size? decoded;
  final listener = ImageStreamListener((info, _) {
    decoded = Size(info.image.width.toDouble(), info.image.height.toDouble());
    info.dispose();
  });
  stream.addListener(listener);
  try {
    final clock = Stopwatch()..start();
    while (decoded == null) {
      if (clock.elapsed > const Duration(seconds: 5)) fail('No $preview image');
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    return decoded!;
  } finally {
    stream.removeListener(listener);
  }
}

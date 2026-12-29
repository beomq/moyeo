import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/photos/viewmodels/photo_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';

import '../../tool/profile_support/fixture.dart';
import '../core/util/settlement_wire_test.dart' show id;
import '../presentation/dashboard/home_phase_fixture.dart';
import 'touch_size_fixture.dart';

class _Picker extends Fake implements ImagePickerService {
  _Picker(this.file);
  final File file;

  @override
  Future<File?> pickSingleImage(
    ImageSource source, {
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  }) async => file;
}

class _Upload extends Fake implements PhotoListViewModel {
  late final pending = Completer<Result<Photo, Exception>>();

  @override
  Future<Result<Photo, Exception>> uploadPhoto(File file) => pending.future;
}

class _Router extends Fake implements GoRouter {
  final routes = <String>[];
  Completer<void>? pending;

  @override
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async {
    routes.add(location);
    pending = Completer<void>();
    await pending!.future;
    return null;
  }
}

class AddRowsServer extends HomeServer {
  final router = _Router();
  final upload = _Upload();
  bool empty = false;
  bool failed = false;
  final photos = schedulePhotos(16);

  Future<void> open(WidgetTester tester, Size size, double scale, bool dark) {
    final file = File.fromUri(
      Uri.parse(photos.first['thumbnail_url'] as String),
    );
    sl.registerSingleton<ImagePickerService>(_Picker(file));
    return openHome(
      tester,
      this,
      size: size,
      scale: scale,
      dark: dark,
      home: InheritedGoRouter(
        goRouter: router,
        child: const TripWorkspaceScreen(tripId: profileTrip),
      ),
      overrides: [photoListViewModelProvider.overrideWith((_, _) => upload)],
    );
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final key = request.url.pathSegments.last;
    if (!const {
      'photos',
      'shopping_items',
      'trip_settlement_snapshot',
      'trip_expense_page',
    }.contains(key)) {
      return super.send(request);
    }
    final response = await super.send(request);
    final dynamic data = jsonDecode(await response.stream.bytesToString());
    final fail = failed && key != 'trip_settlement_snapshot';
    switch (key) {
      case 'photos':
        if (!empty) data.addAll(photos);
      case 'shopping_items':
        final item = data.single as Map;
        data.clear();
        if (!empty) {
          for (var i = 0; i < 12; i++) {
            data.add({...item, 'id': id(100 + i), 'name': '선물 $i'});
          }
        }
      case 'trip_settlement_snapshot':
        data['visible_count'] = empty ? 0 : 12;
        if (empty) {
          data['public_count'] = data['ledger_count'] = 0;
          data['confirmed_total_minor'] = data['shared_total_minor'] = '0';
          data['balances'] = [];
          data['pending'] = null;
        }
      case 'trip_expense_page':
        final rows = data['rows'] as List;
        final meal = rows.single as Map;
        if (empty) rows.clear();
        for (var i = 1; !empty && i < 12; i++) {
          rows.add({
            ...meal,
            'id': id(200 + i),
            'title': '간식 $i',
            'visibility': 'private',
            'usage_type': 'individual',
            'ledger': null,
            'expense_participants': [],
            'shares': [],
            'settlement_kind': 'not_required',
          });
        }
    }
    final bytes = utf8.encode(jsonEncode(fail ? {'message': 'failed'} : data));
    return http.StreamedResponse(
      Stream.value(bytes),
      fail ? 500 : 200,
      request: request,
      headers: response.headers,
      contentLength: bytes.length,
    );
  }
}

void rowTest(
  String name,
  Future<void> Function(WidgetTester, AddRowsServer) body,
) {
  testWidgets(name, (tester) async {
    final server = (await tester.runAsync(() async => AddRowsServer()))!;
    addTearDown(server.dispose);
    await http.runWithClient(() => body(tester, server), () => server);
    expect(server.rejected, 0);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/widgets/add_schedule_dialog.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

const _refused = '일정을 등록하지 못했어요. 잠시 후 다시 시도해 주세요.';

void main() {
  Future<_Writer> open(
    WidgetTester tester, {
    String day = '2026-03-07',
    List<TripStop> stops = const [],
    bool fails = false,
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final repository = _Writer();
    sl.registerSingleton<TripRepository>(repository);
    addTearDown(sl.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
          ),
          currentUserTripWorkspaceProvider.overrideWith(_Workspace.new),
          tripStopsProvider.overrideWith(
            (ref, id) async =>
                fails
                    ? Result.failure(Exception('도시를 불러오지 못했어요.'))
                    : Result.success(stops),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
          home: Scaffold(
            body: AddScheduleDialog(tripId: 'trip', initialDay: day),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repository;
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).at(1), text);
    await tester.tap(find.text('검색'));
    await tester.pumpAndSettle();
  }

  group('이름만 적으면', () {
    const lacks = '이름만 적으면 주소와 길찾기가 없어요.';
    Map<String, dynamic> place(String name, String address) => {
      'name': name,
      'address': address,
      'lat': 35.7,
      'lng': 139.7,
      'category': 'landmark',
    };
    Future<void> name(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pump();
    }

    for (final day in ['2026-03-07', 'wishlist']) {
      testWidgets('없는 것을 말하고 한 번 눌러 그 이름으로 찾는다: $day', (tester) async {
        final repository = await open(
          tester,
          day: day,
          stops: [_stop('도쿄', 1, '2026-03-07', '2026-03-08')],
        );
        repository.found = [place('우에노 공원', '도쿄 다이토구')];
        expect(find.text(lacks), findsNothing);

        await name(tester, '우에노 공원');
        expect(find.text(lacks), findsOneWidget);

        await tester.tap(find.text("'우에노 공원' 찾기"));
        await tester.pumpAndSettle();
        expect(repository.asked, ['도쿄 우에노 공원']);
        await tester.tap(find.text('도쿄 다이토구'));
        await tester.pumpAndSettle();
        expect(find.text(lacks), findsNothing);

        // 찾은 뒤 이름을 바꿔 적어도 장소는 이어져 있다.
        await name(tester, '벚꽃 산책');
        expect(find.text(lacks), findsNothing);
        await tester.tap(find.text('등록 완료'));
        await tester.pump();
        expect(repository.places.single, (name: '우에노 공원', lat: 35.7));
        expect(repository.placeIds, ['place']);
        expect(repository.writes.single.title, '벚꽃 산책');
        repository.reply.complete(Result.failure(Exception('끝')));
        await tester.pumpAndSettle();
      });
    }

    testWidgets('찾지 않아도 이름만으로 등록할 수 있다', (tester) async {
      final repository = await open(tester);
      await name(tester, '  ');
      expect(find.text(lacks), findsNothing);
      await name(tester, '자유 시간');
      await tester.tap(find.text('등록 완료'));
      await tester.pump();
      expect(repository.writes.single.title, '자유 시간');
      expect(repository.placeIds, [null]);
      expect(repository.asked, isEmpty);
      repository.reply.complete(Result.failure(Exception('끝')));
      await tester.pumpAndSettle();
    });

    for (final fails in [false, true]) {
      testWidgets('찾는 동안 다른 이름을 누르면 나중 이름의 답만 보인다: 앞의 실패 $fails', (
        tester,
      ) async {
        final repository = await open(tester);
        final first = repository.held['우에노 공원'] = Completer();
        final second = repository.held['센소지'] = Completer();
        await name(tester, '우에노 공원');
        await tester.tap(find.text("'우에노 공원' 찾기"));
        await tester.pump();
        await name(tester, '센소지');
        await tester.tap(find.text("'센소지' 찾기"));
        await tester.pump();
        expect(repository.asked, ['우에노 공원', '센소지']);

        first.complete(
          fails
              ? Result.failure(Exception('늦은 실패'))
              : Result.success([place('우에노 공원', '다이토구 우에노')]),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('다이토구 우에노'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        // 나중 검색은 아직 돌고 있다.
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        second.complete(Result.success([place('센소지', '다이토구 아사쿠사')]));
        await tester.pumpAndSettle();
        expect(find.text('다이토구 아사쿠사'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });
    }

    testWidgets('앞의 답이 뒤의 답보다 늦게 와도 덮지 않는다', (tester) async {
      final repository = await open(tester);
      final first = repository.held['우에노 공원'] = Completer();
      repository.found = [place('센소지', '다이토구 아사쿠사')];
      await name(tester, '우에노 공원');
      await tester.tap(find.text("'우에노 공원' 찾기"));
      await tester.pump();
      await name(tester, '센소지');
      await tester.tap(find.text("'센소지' 찾기"));
      await tester.pumpAndSettle();
      first.complete(const Result.success([]));
      await tester.pumpAndSettle();
      expect(find.text('다이토구 아사쿠사'), findsOneWidget);
      expect(find.textContaining('검색 결과가 없어요'), findsNothing);
    });

    testWidgets('좁은 화면과 가장 큰 글자에서 긴 이름도 넘치지 않는다', (tester) async {
      await open(tester, size: const Size(320, 568), scale: 1.2);
      await name(tester, '서울숲에서 오래된 친구들과 저녁 식사 후 한강 산책을 하는 일정');
      expect(find.text(lacks), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('장소 검색', () {
    final stops = [
      _stop('요코하마', 2, '2026-03-08', '2026-03-08'),
      _stop('도쿄', 1, '2026-03-07', '2026-03-07'),
    ];

    testWidgets('여행 이름은 보내지 않는다', (tester) async {
      final repository = await open(tester);
      await search(tester, '우에노 공원');
      expect(repository.asked, ['우에노 공원']);
      expect(find.byType(FilterChip), findsNothing);
    });

    testWidgets('도시를 읽지 못해도 적은 그대로 찾는다', (tester) async {
      final repository = await open(tester, fails: true);
      await search(tester, '우에노 공원');
      expect(repository.asked, ['우에노 공원']);
    });

    for (final (day, city) in [('2026-03-07', '도쿄'), ('2026-03-08', '요코하마')]) {
      testWidgets('그날 머무는 도시를 보이게 함께 보내고 뺄 수 있다: $day', (tester) async {
        final repository = await open(tester, day: day, stops: stops);
        final chip = find.widgetWithText(FilterChip, '$city에서 찾기');
        expect(find.byType(FilterChip), findsOneWidget);
        expect(tester.widget<FilterChip>(chip).selected, isTrue);
        await search(tester, '라멘');
        await search(tester, '$city 라멘');

        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.widget<FilterChip>(chip).selected, isFalse);
        await search(tester, '라멘');
        expect(repository.asked, ['$city 라멘', '$city 라멘', '라멘']);
      });
    }

    testWidgets('날짜가 없으면 모든 도시에서 하나를 고른다', (tester) async {
      final repository = await open(tester, day: 'wishlist', stops: stops);
      expect(
        [
          for (final chip in tester.widgetList<FilterChip>(
            find.byType(FilterChip),
          ))
            ((chip.label as Text).data, chip.selected),
        ],
        [('도쿄에서 찾기', true), ('요코하마에서 찾기', false)],
      );
      await tester.tap(find.text('요코하마에서 찾기'));
      await tester.pumpAndSettle();
      await search(tester, '라멘');
      expect(repository.asked, ['요코하마 라멘']);
    });

    testWidgets('못 찾으면 무엇을 찾았는지와 함께 말한다', (tester) async {
      final repository = await open(tester, stops: stops);
      await search(tester, '우에노 공원');
      expect(
        find.text("'도쿄 우에노 공원' 검색 결과가 없어요. 도시를 빼거나 이름을 바꿔 다시 찾아 보세요."),
        findsOneWidget,
      );

      await tester.tap(find.text('도쿄에서 찾기'));
      await search(tester, '우에노 공원');
      expect(
        find.text("'우에노 공원' 검색 결과가 없어요. 이름을 바꿔 다시 찾아 보세요."),
        findsOneWidget,
      );

      repository.found = [
        {
          'name': '우에노 공원',
          'address': '도쿄 다이토구',
          'lat': 35.7,
          'lng': 139.7,
          'category': 'landmark',
        },
      ];
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(repository.asked, hasLength(3));
      expect(find.textContaining('검색 결과가 없어요'), findsNothing);
      expect(find.text('도쿄 다이토구'), findsOneWidget);
    });

    testWidgets('좁은 화면과 가장 큰 글자에서도 넘치지 않는다', (tester) async {
      await open(
        tester,
        day: 'wishlist',
        stops: stops,
        size: const Size(320, 568),
        scale: 1.2,
      );
      await search(tester, '이름이 아주 긴 동네 골목의 작은 식당');
      expect(tester.takeException(), isNull);
    });
  });

  for (final day in ['2026-03-07', 'wishlist']) {
    testWidgets('등록 중에는 한 번만 보내고 거절 뒤에는 수정한 값으로 재시도한다: $day', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final repository = _Writer();
      sl.registerSingleton<TripRepository>(repository);
      addTearDown(sl.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
            ),
            currentUserTripWorkspaceProvider.overrideWith(_Workspace.new),
          ],
          child: MaterialApp(
            theme: lightTheme,
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(day == 'wishlist' ? 1.35 : 1),
                  ),
                  child: child!,
                ),
            home: Scaffold(
              body: AddScheduleDialog(tripId: 'trip', initialDay: day),
            ),
          ),
        ),
      );
      final title = find.byType(TextField).first;
      final memo = find.byType(TextField).last;
      final submit = find.text('등록 완료');
      await tester.enterText(title, '첫 일정');
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(repository.writes, hasLength(1));
      expect(repository.writes.single.title, '첫 일정');
      expect(
        tester.widget<FilledButton>(find.bySubtype<FilledButton>()).onPressed,
        isNull,
      );
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();

      repository.reply.complete(Result.failure(Exception('등록 거절')));
      await tester.pumpAndSettle();
      expect(find.text(_refused), findsOneWidget);
      expect(find.textContaining('등록 거절'), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      const revised = '서울숲에서 오래된 친구들과 저녁 식사 후 한강 산책을 하는 일정';
      await tester.enterText(title, revised);
      await tester.enterText(memo, '새 메모');
      repository.reply = Completer();
      await tester.tap(submit);
      await tester.pump();
      expect(repository.writes, hasLength(2));
      expect(repository.writes.last, (
        title: revised,
        memo: '새 메모',
        status: day == 'wishlist' ? 'wishlist' : 'confirmed',
      ));
      repository.reply.complete(Result.failure(Exception('재시도 거절')));
      await tester.pumpAndSettle();
      expect(find.text(_refused), findsOneWidget);
      expect(find.textContaining('재시도 거절'), findsNothing);
    });
  }
}

TripStop _stop(String city, int position, String? from, String? to) => TripStop(
  id: city,
  tripId: 'trip',
  destinationId: city,
  position: position,
  localStartDate: from,
  localEndDate: to,
  timezone: null,
  visitKind: 'planned',
  createdBy: null,
  createdAt: '',
  updatedAt: '',
  destination: DestinationIdentity(
    id: city,
    scope: 'city',
    cityId: null,
    countryIso2: 'JP',
    admin1Code: null,
    admin1Name: null,
    cityName: city,
    latitude: null,
    longitude: null,
    timezone: null,
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: null,
    confirmedAt: '',
  ),
);

class _Writer implements TripRepository {
  final asked = <String>[];
  List<Map<String, dynamic>> found = const [];

  /// 답을 붙들어 둘 검색. 없으면 [found]로 바로 답한다.
  final held = <String, Completer<Result<List<dynamic>, Exception>>>{};
  final places = <({String name, double lat})>[];
  final placeIds = <String?>[];

  @override
  Future<Result<List<dynamic>, Exception>> searchGooglePlaces(
    String searchQuery,
  ) async {
    asked.add(searchQuery);
    return held[searchQuery]?.future ?? Result.success(found);
  }

  @override
  Future<Result<String, Exception>> createPlace({
    String? placeId,
    required String tripId,
    required String name,
    required String address,
    required double lat,
    required double lng,
    required String category,
    required String memo,
  }) async {
    places.add((name: name, lat: lat));
    return const Result.success('place');
  }

  final writes = <({String title, String memo, String status})>[];
  var reply = Completer<Result<void, Exception>>();

  @override
  Future<Result<void, Exception>> createSchedule({
    required String scheduleId,
    required String tripId,
    required String title,
    required String description,
    required String startAt,
    required int sortOrder,
    required String status,
    required String? placeId,
  }) {
    placeIds.add(placeId);
    writes.add((
      title: title,
      memo: jsonDecode(description)['memo'] as String,
      status: status,
    ));
    return reply.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Workspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) => const TripWorkspaceState.success(
    TripWorkspace(
      trip: Trip(
        id: 'trip',
        title: '서울 여행',
        startDate: '2026-03-07',
        endDate: '2026-03-08',
        description: '',
        baseCurrency: 'KRW',
      ),
      members: [],
      places: [],
      schedules: [],
      photos: [],
      scheduleVotes: [],
      shoppingItems: [],
      expenses: [],
    ),
  );
}

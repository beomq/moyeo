import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:moyeo/presentation/visit_share/visit_share_controller.dart';
import 'package:moyeo/presentation/visit_share/visit_share_service.dart';

void main() {
  test('ledger loading preserves the current account nickname', () async {
    final container = ProviderContainer(overrides: [
      visitMapAccountKeyProvider.overrideWithValue('account-a'),
      visitMapGatewayProvider.overrideWithValue(_emptyGateway),
      visitShareDestinationsProvider.overrideWithValue(() async => const Result.success([])),
    ]);
    addTearDown(container.dispose);
    container.listen(visitShareControllerProvider, (_, _) {});
    await container.read(visitShareControllerProvider.notifier).initialize(
      nickname: 'Current nickname',
    );
    expect(container.read(visitShareControllerProvider).nickname,
        'Current nickname');
  });

  test(
    'account generation replacement clears state and ignores stale load',
    () async {
      final account = StateProvider<Object?>((ref) => ('user-a', 1));
      final gateway = _ControlledGateway();
      final container = ProviderContainer(
        overrides: [
          visitMapAccountKeyProvider.overrideWith((ref) => ref.watch(account)),
          visitMapGatewayProvider.overrideWithValue(gateway.gateway),
          visitShareDestinationsProvider.overrideWithValue(() => gateway._current!.destinations.future),
        ],
      );
      addTearDown(container.dispose);
      var leakedOldState = false;
      final freshState = Completer<VisitShareState>();
      container.listen(visitShareControllerProvider, (_, next) {
        leakedOldState |= next.journeyCount == 99;
        if (next.journeyCount == 2 && !freshState.isCompleted) {
          freshState.complete(next);
        }
      }, fireImmediately: true);

      final first = await gateway.nextRequest;
      container.read(account.notifier).state = ('user-b', 2);
      final second = await gateway.nextRequest;

      first.complete(_summaryFor('AA', journeyCount: 99), const []);
      second.complete(_summaryFor('BB', journeyCount: 2), const []);
      final state = await freshState.future;
      expect(leakedOldState, isFalse);
      expect(state.journeyCount, 2);
      expect(state.countryVisitCounts, {'BB': 1});
      expect(state.countryVisitCounts, isNot(contains('AA')));
    },
  );

  test('account replacement during capture never shares the old PNG', () async {
    final account = StateProvider<Object?>((ref) => ('user-a', 1));
    final service = _ControlledShareService();
    final container = _readyContainer(account: account, service: service);
    addTearDown(container.dispose);
    final capture = Completer<Uint8List>();

    final sharing = container
        .read(visitShareControllerProvider.notifier)
        .renderAndShare(() => capture.future, _origin);
    expect(
      container.read(visitShareControllerProvider).actionStatus,
      VisitShareActionStatus.rendering,
    );

    container.read(account.notifier).state = ('user-b', 2);
    capture.complete(_png);
    expect(await sharing, isNull);
    expect(service.calls, 0);
    final state = container.read(visitShareControllerProvider);
    expect(state.countryVisitCounts, isEmpty);
    expect(state.nickname, isNull);
    expect(state.scope, VisitShareScope.countriesOnly);
    expect(state.ratio, VisitShareRatio.portrait);
  });

  test('privacy option change during capture supersedes the PNG', () async {
    final account = StateProvider<Object?>((ref) => ('user-a', 1));
    final service = _ControlledShareService();
    final container = _readyContainer(account: account, service: service);
    addTearDown(container.dispose);
    final capture = Completer<Uint8List>();
    final controller = container.read(visitShareControllerProvider.notifier);

    final sharing = controller.renderAndShare(() => capture.future, _origin);
    controller.selectScope(VisitShareScope.countriesAndCities);
    capture.complete(_png);

    expect(await sharing, isNull);
    expect(service.calls, 0);
    expect(
      container.read(visitShareControllerProvider).scope,
      VisitShareScope.countriesAndCities,
    );
    expect(
      container.read(visitShareControllerProvider).actionStatus,
      VisitShareActionStatus.idle,
    );
  });

  test('disposal during capture prevents state and native writes', () async {
    final account = StateProvider<Object?>((ref) => ('user-a', 1));
    final service = _ControlledShareService();
    final container = _readyContainer(account: account, service: service);
    final capture = Completer<Uint8List>();
    final sharing = container
        .read(visitShareControllerProvider.notifier)
        .renderAndShare(() => capture.future, _origin);

    container.dispose();
    capture.complete(_png);

    expect(await sharing, isNull);
    expect(service.calls, 0);
  });

  test('disposal while native share awaits prevents a result write', () async {
    final account = StateProvider<Object?>((ref) => ('user-a', 1));
    final service = _ControlledShareService();
    final container = _readyContainer(account: account, service: service);
    final sharing = container
        .read(visitShareControllerProvider.notifier)
        .renderAndShare(() async => _png, _origin);

    await service.called;
    container.dispose();
    service.result.complete(VisitNativeShareResult.success);

    expect(await sharing, isNull);
    expect(service.calls, 1);
  });

  test(
    'double share is ignored and a native dismissal completes once',
    () async {
      final account = StateProvider<Object?>((ref) => ('user-a', 1));
      final service = _ControlledShareService();
      final container = _readyContainer(account: account, service: service);
      addTearDown(container.dispose);
      final capture = Completer<Uint8List>();
      final controller = container.read(visitShareControllerProvider.notifier);

      final first = controller.renderAndShare(() => capture.future, _origin);
      final second = controller.renderAndShare(() async => _png, _origin);
      expect(await second, isNull);
      capture.complete(_png);
      await service.called;
      service.result.complete(VisitNativeShareResult.dismissed);

      expect(await first, VisitShareActionStatus.dismissed);
      expect(service.calls, 1);
      expect(
        container.read(visitShareControllerProvider).actionStatus,
        VisitShareActionStatus.dismissed,
      );
    },
  );

  test(
    'markers require visited rows with matching country and city identity',
    () async {
      final account = StateProvider<Object?>((ref) => ('user-a', 1));
      final service = _ControlledShareService();
      final container = ProviderContainer(
        overrides: [
          visitMapAccountKeyProvider.overrideWith((ref) => ref.watch(account)),
          visitShareServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(visitShareControllerProvider.notifier)
          .initialize(
            summary: const PersonalVisitSummary(
              journeyCount: 1,
              countries: [
                PersonalVisitCountrySummary(countryIso2: 'IT', visitCount: 1),
              ],
              cities: [
                PersonalVisitCitySummary(
                  cityId: 'rome',
                  countryIso2: 'IT',
                  visitCount: 1,
                ),
              ],
            ),
            destinations: [
              _destination(
                cityId: 'rome',
                countryIso2: 'IT',
                kind: PersonalVisitKind.transit,
              ),
              _destination(cityId: 'rome', countryIso2: 'FR'),
              _destination(cityId: 'milan', countryIso2: 'IT'),
            ],
          );

      expect(container.read(visitShareControllerProvider).cityMarkers, isEmpty);
    },
  );
}

ProviderContainer _readyContainer({
  required StateProvider<Object?> account,
  required VisitShareService service,
}) {
  final container = ProviderContainer(
    overrides: [
      visitMapAccountKeyProvider.overrideWith((ref) => ref.watch(account)),
      visitMapGatewayProvider.overrideWithValue(_emptyGateway),
      visitShareDestinationsProvider.overrideWithValue(() async => const Result.success([])),
      visitShareServiceProvider.overrideWithValue(service),
    ],
  );
  container
      .read(visitShareControllerProvider.notifier)
      .initialize(
        summary: _summaryFor('IT', journeyCount: 1),
        destinations: const [],
        nickname: 'Old nickname',
      );
  return container;
}

PersonalVisitSummary _summaryFor(
  String countryIso2, {
  required int journeyCount,
}) => PersonalVisitSummary(
  journeyCount: journeyCount,
  countries: [
    PersonalVisitCountrySummary(countryIso2: countryIso2, visitCount: 1),
  ],
  cities: const [],
);

PersonalVisitDestination _destination({
  required String cityId,
  required String countryIso2,
  PersonalVisitKind kind = PersonalVisitKind.visited,
}) => PersonalVisitDestination(
  id: '$countryIso2-$cityId-${kind.name}',
  journeyId: 'journey',
  sourceStopId: null,
  destinationId: cityId,
  countryIso2: countryIso2,
  admin1Code: null,
  cityId: cityId,
  cityName: cityId,
  latitude: 41.9,
  longitude: 12.5,
  timezone: 'Europe/Rome',
  visitKind: kind,
  localStartDate: DateTime(2026),
  localEndDate: DateTime(2026),
);

class _ControlledGateway {
  final _pending = <_GatewayRequest>[];
  final _waiters = <Completer<_GatewayRequest>>[];
  _GatewayRequest? _current;

  late final gateway = VisitMapGateway(
    getSummary: () {
      final request = _GatewayRequest();
      _current = request;
      if (_waiters.isEmpty) {
        _pending.add(request);
      } else {
        _waiters.removeAt(0).complete(request);
      }
      return request.summary.future;
    },
    listAllDestinations: () => fail('Share must not read the editing ledger'),
    listCountries:
        () async => const Result<List<CountryOption>, Exception>.success([]),
  );

  Future<_GatewayRequest> get nextRequest {
    if (_pending.isNotEmpty) return Future.value(_pending.removeAt(0));
    final waiter = Completer<_GatewayRequest>();
    _waiters.add(waiter);
    return waiter.future;
  }
}

class _GatewayRequest {
  final summary = Completer<Result<PersonalVisitSummary, Exception>>();
  final destinations =
      Completer<Result<List<PersonalVisitDestination>, Exception>>();

  void complete(
    PersonalVisitSummary value,
    List<PersonalVisitDestination> rows,
  ) {
    summary.complete(Result.success(value));
    destinations.complete(Result.success(rows));
  }
}

class _ControlledShareService implements VisitShareService {
  int calls = 0;
  final calledSignal = Completer<void>();
  final result = Completer<VisitNativeShareResult>();

  Future<void> get called => calledSignal.future;

  @override
  Future<VisitNativeShareResult> sharePng({
    required Uint8List pngBytes,
    required Rect sharePositionOrigin,
  }) {
    calls++;
    if (!calledSignal.isCompleted) calledSignal.complete();
    return result.future;
  }
}

final _emptyGateway = VisitMapGateway(
  getSummary:
      () async => const Result.success(
        PersonalVisitSummary(journeyCount: 0, countries: [], cities: []),
      ),
  listAllDestinations: () async => const Result.success([]),
  listCountries: () async => const Result.success([]),
);
final _png = Uint8List.fromList([137, 80, 78, 71]);
const _origin = Rect.fromLTWH(0, 0, 44, 44);

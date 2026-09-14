import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

const _workdir = '/tmp/moyeo-mobile-global-94c524ca';

void main() {
  test(
    'local lifecycle deletes a dedicated trip after its three stops reach zero',
    () async {
      expect(Platform.environment['MOYEO_LOCAL_SUPABASE_WORKDIR'], _workdir);
      final statusProcess = await Process.run('supabase', [
        'status',
        '--workdir',
        _workdir,
        '-o',
        'json',
      ]);
      expect(statusProcess.exitCode, 0);
      final status =
          jsonDecode(statusProcess.stdout.toString()) as Map<String, dynamic>;
      final apiUrl = status['API_URL']! as String;
      expect(Uri.parse(apiUrl).port, 56321);
      expect(Uri.parse(status['DB_URL']! as String).port, 56322);
      final owner = _client(apiUrl, status['ANON_KEY'] as String);
      final service = _client(apiUrl, status['SERVICE_ROLE_KEY'] as String);
      String? tripId;
      String? ownerId;
      addTearDown(() async {
        if (tripId != null) {
          await service.from('trips').delete().eq('id', tripId);
        }
        if (ownerId != null) await service.auth.admin.deleteUser(ownerId);
        owner.dispose();
        service.dispose();
      });

      final suffix = const Uuid().v4();
      final password = 'Local-only-$suffix-A9!';
      final auth = await owner.auth.signUp(
        email: 'empty-stop-delete-$suffix@example.test',
        password: password,
      );
      ownerId = auth.user!.id;
      expect(auth.session, isNotNull);

      final tripRepository = TripRepository(client: owner);
      final fixtureTripId = _success(
        await tripRepository.createTripWithOwner(
          title: 'LOCAL empty-stop deletion fixture $suffix',
          startDate: '2026-09-01',
          endDate: '2026-09-10',
          country: 'Japan',
          city: 'fixture only',
          currency: 'JPY',
        ),
      );
      tripId = fixtureTripId;
      final destinationRepository = DestinationRepository(client: owner);
      final stopIds = <String>[];
      for (final query in ['Tokyo', 'Osaka', 'Kyoto']) {
        final city = _success(
          await destinationRepository.browseCities(
            countryIso2: 'JP',
            query: query,
            limit: 10,
          ),
        ).firstWhere((candidate) => candidate.nameAscii == query);
        final destinationId = _success(
          await destinationRepository.confirmCatalogDestination(
            tripId: fixtureTripId,
            cityId: city.cityId,
            countryIso2: city.countryIso2,
          ),
        );
        stopIds.add(
          _success(
            await destinationRepository.upsertStop(
              stopId: null,
              tripId: fixtureTripId,
              destinationId: destinationId,
              position: stopIds.length,
              localStartDate: null,
              localEndDate: null,
              timezone: null,
              visitKind: 'visit',
            ),
          ).id,
        );
      }
      expect(
        _success(await destinationRepository.listStops(fixtureTripId)),
        hasLength(3),
      );

      for (final stopId in stopIds) {
        _success(await destinationRepository.deleteStop(stopId));
      }
      expect(
        _success(await destinationRepository.listStops(fixtureTripId)),
        isEmpty,
      );

      Object? lifecycleError;
      final deletion = await tripRepository.deleteTrip(fixtureTripId);
      deletion.when(
        success: (_) {},
        failure: (error) => lifecycleError = error,
      );
      final remaining = await service
          .from('trips')
          .select('id,title')
          .eq('id', fixtureTripId);
      // Machine-readable evidence from the real repository/Edge contract.
      // ignore: avoid_print
      print(
        jsonEncode({
          'fixtureTrip': fixtureTripId,
          'titlePrefix': 'LOCAL empty-stop deletion fixture',
          'stopCounts': {'before': 3, 'after': 0},
          'repositoryError': lifecycleError?.toString(),
          'remainingTripRows': remaining.length,
        }),
      );

      expect(lifecycleError, isNull);
      expect(remaining, isEmpty);
      final queuesDrained = await service.rpc(
        'drain_account_erasure_queues',
        params: {
          'p_subject_id': ownerId,
          'p_owned_trip_ids': [fixtureTripId],
        },
      );
      expect(queuesDrained, isTrue);
      tripId = null;
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}

SupabaseClient _client(String url, String key) => SupabaseClient(
  url,
  key,
  authOptions: const AuthClientOptions(
    authFlowType: AuthFlowType.implicit,
    autoRefreshToken: false,
  ),
);

T _success<T>(Result<T, Exception> result) => result.when(
  success: (value) => value,
  failure: (error) => throw TestFailure('expected success: $error'),
);

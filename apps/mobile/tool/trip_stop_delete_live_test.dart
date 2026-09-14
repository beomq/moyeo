import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

const _workdir = '/tmp/moyeo-mobile-global-94c524ca';

void main() {
  test(
    'local 56321 middle-stop deletion changes 3 rows to 2 only',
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
      final viewer = _client(apiUrl, status['ANON_KEY'] as String);
      final service = _client(apiUrl, status['SERVICE_ROLE_KEY'] as String);
      String? tripId;
      String? ownerId;
      String? viewerId;
      addTearDown(() async {
        if (tripId != null) {
          await service.from('trips').delete().eq('id', tripId);
        }
        if (viewerId != null) await service.auth.admin.deleteUser(viewerId);
        if (ownerId != null) await service.auth.admin.deleteUser(ownerId);
        owner.dispose();
        viewer.dispose();
        service.dispose();
      });

      final suffix = const Uuid().v4();
      final password = 'Local-only-$suffix-A9!';
      final ownerAuth = await owner.auth.signUp(
        email: 'stop-delete-owner-$suffix@example.test',
        password: password,
      );
      final viewerAuth = await viewer.auth.signUp(
        email: 'stop-delete-viewer-$suffix@example.test',
        password: password,
      );
      ownerId = ownerAuth.user!.id;
      viewerId = viewerAuth.user!.id;
      expect(ownerAuth.session, isNotNull);
      expect(viewerAuth.session, isNotNull);

      final fixtureTripId = _success(
        await TripRepository(client: owner).createTripWithOwner(
          title: 'LOCAL stop deletion fixture $suffix',
          startDate: '2026-09-01',
          endDate: '2026-09-10',
          country: 'Japan',
          city: 'fixture only',
          currency: 'JPY',
        ),
      );
      tripId = fixtureTripId;
      await service.from('trip_members').insert({
        'trip_id': fixtureTripId,
        'user_id': viewerId,
        'role': 'viewer',
        'status': 'accepted',
        'joined_at': DateTime.now().toUtc().toIso8601String(),
      });

      final repository = DestinationRepository(client: owner);
      final cities = <CatalogCity>[];
      for (final query in ['Tokyo', 'Osaka', 'Kyoto']) {
        cities.add(
          _success(
            await repository.browseCities(
              countryIso2: 'JP',
              query: query,
              limit: 10,
            ),
          ).firstWhere((city) => city.nameAscii == query),
        );
      }
      final stops = <TripStop>[];
      for (var index = 0; index < cities.length; index++) {
        final city = cities[index];
        final destinationId = _success(
          await repository.confirmCatalogDestination(
            tripId: fixtureTripId,
            cityId: city.cityId,
            countryIso2: city.countryIso2,
          ),
        );
        stops.add(
          _success(
            await repository.upsertStop(
              stopId: null,
              tripId: fixtureTripId,
              destinationId: destinationId,
              position: index,
              localStartDate: null,
              localEndDate: null,
              timezone: null,
              visitKind: 'visit',
            ),
          ),
        );
      }
      final middle = stops[1];
      final scheduleId = const Uuid().v4();
      await service.from('schedules').insert({
        'id': scheduleId,
        'trip_id': fixtureTripId,
        'title': 'middle stop reference',
        'stop_id': middle.id,
        'start_at': null,
        'end_at': null,
        'status': 'wishlist',
        'created_by': ownerId,
      });

      final before = await _serviceStops(service, fixtureTripId);
      expect(before, hasLength(3));
      expect(
        before.map((row) => row['id']).toSet(),
        stops.map((stop) => stop.id).toSet(),
      );
      expect(
        {for (final row in before) row['id']: row['position']},
        {for (final stop in stops) stop.id: stop.position},
      );

      final denied = await DestinationRepository(
        client: viewer,
      ).deleteStop(middle.id);
      expect(denied, isA<Failure<void, Exception>>());
      expect(await _serviceStops(service, fixtureTripId), hasLength(3));

      _success(await repository.deleteStop(middle.id));

      final after = await _serviceStops(service, fixtureTripId);
      expect(after, hasLength(2));
      expect(after.map((row) => row['id']).toSet(), {
        stops.first.id,
        stops.last.id,
      });
      expect(
        {for (final row in after) row['id']: row['position']},
        {stops.first.id: 0, stops.last.id: 2},
      );
      final listed = _success(await repository.listStops(fixtureTripId));
      expect(listed.map((stop) => stop.id), [stops.first.id, stops.last.id]);
      expect(listed.every((stop) => stop.destination != null), isTrue);
      expect(
        listed.every((stop) => stop.destination!.cityName?.isNotEmpty == true),
        isTrue,
      );
      final referencedSchedule =
          await service
              .from('schedules')
              .select('id,stop_id')
              .eq('id', scheduleId)
              .single();
      expect(referencedSchedule, {'id': scheduleId, 'stop_id': null});
      final identities = await service
          .from('destination_identities')
          .select('id')
          .inFilter('id', stops.map((stop) => stop.destinationId).toList());
      expect(identities, hasLength(3));

      // Machine-readable evidence in the one test invocation.
      // ignore: avoid_print
      print(
        jsonEncode({
          'fixtureTrip': fixtureTripId,
          'titlePrefix': 'LOCAL stop deletion fixture',
          'databaseCounts': {'before': before.length, 'after': after.length},
          'deletedIds': [middle.id],
          'remainingIds': listed.map((stop) => stop.id).toList(),
          'remainingPositions': listed.map((stop) => stop.position).toList(),
          'remainingDisplayNames':
              listed.map((stop) => stop.destination!.cityName).toList(),
          'viewerDeleteFailed': true,
          'schedulePreservedWithNullStop': true,
          'destinationIdentityCount': identities.length,
        }),
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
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

Future<List<Map<String, dynamic>>> _serviceStops(
  SupabaseClient service,
  String tripId,
) async {
  final response = await service
      .from('trip_stops')
      .select('id,position')
      .eq('trip_id', tripId)
      .order('position')
      .order('id');
  return response;
}

T _success<T>(Result<T, Exception> result) => result.when(
  success: (value) => value,
  failure: (error) => throw TestFailure('expected success: $error'),
);

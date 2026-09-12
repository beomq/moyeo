import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

void main() {
  test(
    'production gateway creates and upserts against the real backend',
    () async {
      final workdir = Platform.environment['MOYEO_LOCAL_SUPABASE_WORKDIR'];
      expect(workdir, '/tmp/moyeo-mobile-global-94c524ca');
      final status = await Process.run('supabase', [
        'status', '--workdir', workdir!, '-o', 'json',
      ]);
      expect(status.exitCode, 0);
      final decoded = jsonDecode(status.stdout.toString());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected local Supabase status object');
      }
      final url = _statusString(decoded, 'API_URL');
      final uri = Uri.parse(url);
      expect(uri.scheme, 'http');
      expect(uri.host, '127.0.0.1');
      expect(uri.port, 56321);
      final anonKey = _statusString(decoded, 'ANON_KEY');
      final serviceRoleKey = _statusString(decoded, 'SERVICE_ROLE_KEY');
      final client = SupabaseClient(
        url,
        anonKey,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
          autoRefreshToken: false,
        ),
      );
      final service = SupabaseClient(url, serviceRoleKey);
      String? userId;
      String? tripId;
      String? destinationId;
      addTearDown(() async {
        if (tripId != null) {
          await service.from('trips').delete().eq('id', tripId);
        }
        if (destinationId != null) {
          await service
              .from('destination_identities')
              .delete()
              .eq('id', destinationId);
        }
        if (userId != null) await service.auth.admin.deleteUser(userId);
        client.dispose();
        service.dispose();
      });

      final suffix = const Uuid().v4();
      final auth = await client.auth.signUp(
        email: 'gateway-$suffix@example.test',
        password: 'Local-only-$suffix-A9!',
      );
      userId = auth.user!.id;
      final gateway = RepositoryGlobalTripGateway(
        destinations: DestinationRepository(client: client),
        trips: TripRepository(client: client),
      );
      final createdTripId = _success(
        await gateway.createTrip(
          title: 'Gateway contract $suffix',
          startDate: '2026-10-03',
          endDate: '2026-10-05',
          country: 'Japan',
          city: 'Tokyo',
          currency: 'KRW',
        ),
      );
      tripId = createdTripId;
      final cities = _success(
        await gateway.browseCities(
          countryIso2: 'JP',
          query: 'Tokyo',
          limit: 10,
        ),
      );
      final tokyo = cities.firstWhere((city) => city.nameAscii == 'Tokyo');
      final confirmedDestinationId = _success(
        await gateway.confirmDestination(
          tripId: createdTripId,
          selection: GlobalDestinationSelection.catalog(tokyo),
        ),
      );

      destinationId = confirmedDestinationId;
      final stop = _success(
        await gateway.upsertStop(
          stopId: null,
          tripId: createdTripId,
          destinationId: confirmedDestinationId,
          position: 0,
          localStartDate: null,
          localEndDate: null,
          timezone: tokyo.timezone,
        ),
      );

      expect(stop.tripId, tripId);
      expect(stop.destinationId, destinationId);
      expect(stop.visitKind, 'visit');
      expect(stop.localStartDate, isNull);
      expect(stop.localEndDate, isNull);
    },
  );
}

String _statusString(Map<String, dynamic> status, String key) {
  final value = status[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Missing local status field: $key');
  }
  return value;
}

T _success<T>(Result<T, Exception> result) => result.when(
  success: (value) => value,
  failure: (error) => throw TestFailure('expected success: $error'),
);

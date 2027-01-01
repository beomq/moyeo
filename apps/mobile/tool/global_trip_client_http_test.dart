import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/global_currency_requests.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/personal_visit_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

const _expectedWorkdir = '/tmp/moyeo-mobile-global-94c524ca';
const _expectedApiPort = 26321;
const _expectedDbPort = 26322;

void main() {
  test(
    'real Flutter repositories honor the global-trip local wire contract',
    () async {
      final evidence = <String, Object?>{
        'artifact': 'global_trip_client_http_test',
        'stack': <String, Object?>{
          'workdir': _expectedWorkdir,
          'api': 'http://127.0.0.1:$_expectedApiPort',
          'databasePort': _expectedDbPort,
          'credentials': 'redacted',
        },
        'checks': <Map<String, Object?>>[],
        'paidProviderCalls': 0,
        'invocation':
            'MOYEO_LOCAL_SUPABASE_WORKDIR=$_expectedWorkdir '
            'MOYEO_CLIENT_HTTP_EVIDENCE_DIR='
            '/Users/beomseok/Desktop/프로젝트/trip/.omo/evidence/'
            'global-trip-mobile/client-http '
            'fvm flutter test --no-pub tool/global_trip_client_http_test.dart',
      };
      final checks = evidence['checks']! as List<Map<String, Object?>>;
      final ownedUserIds = <String>[];
      final ownedTripIds = <String>[];
      final ownedDestinationIds = <String>[];
      final ownedPlaceIds = <String>[];
      final ownedJourneyIds = <String>[];
      final clients = <SupabaseClient>[];
      SupabaseClient? serviceClient;
      Object? testFailure;
      StackTrace? testFailureTrace;

      try {
        final environmentWorkdir =
            Platform.environment['MOYEO_LOCAL_SUPABASE_WORKDIR'];
        expect(
          environmentWorkdir,
          _expectedWorkdir,
          reason: 'MOYEO_LOCAL_SUPABASE_WORKDIR must select the owned stack',
        );
        final evidenceDirectory =
            Platform.environment['MOYEO_CLIENT_HTTP_EVIDENCE_DIR'];
        expect(evidenceDirectory, isNotNull);
        expect(evidenceDirectory, isNotEmpty);

        final status = await _readLocalStatus(environmentWorkdir!);
        final apiUri = Uri.parse(status.required('API_URL'));
        final databaseUri = Uri.parse(status.required('DB_URL'));
        expect(apiUri.scheme, 'http');
        expect(apiUri.host, '127.0.0.1');
        expect(apiUri.port, _expectedApiPort);
        expect(databaseUri.host, '127.0.0.1');
        expect(databaseUri.port, _expectedDbPort);
        await _requireLoopbackApi(apiUri);
        checks.add({'name': 'stack_selector_and_loopback', 'ok': true});

        final anonKey = status.required('ANON_KEY');
        final serviceRoleKey = status.required('SERVICE_ROLE_KEY');
        final ownerClient = _client(apiUri, anonKey);
        final memberClient = _client(apiUri, anonKey);
        final thirdClient = _client(apiUri, anonKey);
        final anonymousClient = _client(apiUri, anonKey);
        serviceClient = _client(apiUri, serviceRoleKey);
        clients.addAll([
          ownerClient,
          memberClient,
          thirdClient,
          anonymousClient,
          serviceClient,
        ]);

        final suffix = const Uuid().v4();
        final password = 'Local-only-$suffix-A9!';
        final ownerAuth = await ownerClient.auth.signUp(
          email: 'omo-client-owner-$suffix@example.test',
          password: password,
        );
        final memberAuth = await memberClient.auth.signUp(
          email: 'omo-client-member-$suffix@example.test',
          password: password,
        );
        final thirdAuth = await thirdClient.auth.signUp(
          email: 'omo-client-third-$suffix@example.test',
          password: password,
        );
        final ownerId = ownerAuth.user!.id;
        final memberId = memberAuth.user!.id;
        final thirdId = thirdAuth.user!.id;
        expect(ownerAuth.session, isNotNull);
        expect(memberAuth.session, isNotNull);
        expect(thirdAuth.session, isNotNull);
        ownedUserIds.addAll([ownerId, memberId, thirdId]);
        checks.add({'name': 'auth_signup_sessions', 'ok': true, 'count': 3});

        final anonymousCountries =
            await DestinationRepository(
              client: anonymousClient,
            ).listCountries();
        expect(
          anonymousCountries,
          isA<Failure<List<CountryOption>, Exception>>(),
        );
        checks.add({'name': 'anonymous_catalog_denied', 'ok': true});

        final tripRepository = TripRepository(client: ownerClient);
        final tripId = _success(
          await tripRepository.createTripWithOwner(
            title: 'OMO global client $suffix',
            startDate: '2026-10-03',
            endDate: '2026-10-12',
            country: 'Japan',
            city: 'Tokyo / Osaka',
            currency: 'KRW',
          ),
        );
        ownedTripIds.add(tripId);
        final memberTripRepository = TripRepository(client: memberClient);
        final memberTripId = _success(
          await memberTripRepository.createTripWithOwner(
            title: 'OMO provider reuse $suffix',
            startDate: '2026-11-01',
            endDate: '2026-11-03',
            country: 'Japan',
            city: 'Tokyo',
            currency: 'KRW',
          ),
        );
        ownedTripIds.add(memberTripId);

        final destinations = DestinationRepository(client: ownerClient);
        final countries = _success(await destinations.listCountries());
        expect(countries.length, 252);
        expect(countries.any((country) => country.iso2 == 'JP'), isTrue);
        final cities = _success(
          await destinations.browseCities(
            countryIso2: 'JP',
            query: 'Tokyo',
            limit: 10,
          ),
        );
        expect(cities, isNotEmpty);
        final tokyo = cities.firstWhere((city) => city.nameAscii == 'Tokyo');
        final osaka = _success(
          await destinations.browseCities(
            countryIso2: 'JP',
            query: 'Osaka',
            limit: 10,
          ),
        ).firstWhere((city) => city.nameAscii == 'Osaka');
        expect(
          await destinations.browseCities(countryIso2: 'JP', limit: 0),
          isA<Failure<List<CatalogCity>, Exception>>(),
        );
        checks.add({
          'name': 'country_city_catalog_and_malformed_limit',
          'ok': true,
          'countryCount': countries.length,
          'cities': [tokyo.nameAscii, osaka.nameAscii],
        });

        final providerPlaceId = 'shared-provider-$suffix';
        final tokyoIdentityId = _success(
          await destinations.confirmCatalogDestination(
            tripId: tripId,
            cityId: tokyo.cityId,
            countryIso2: 'JP',
            providerPlaceId: providerPlaceId,
          ),
        );
        ownedDestinationIds.add(tokyoIdentityId);
        final tokyoStop = _success(
          await destinations.upsertStop(
            stopId: null,
            tripId: tripId,
            destinationId: tokyoIdentityId,
            position: 0,
            localStartDate: '2026-10-03',
            localEndDate: '2026-10-07',
            timezone: tokyo.timezone,
            visitKind: 'visit',
          ),
        );

        final memberDestinations = DestinationRepository(client: memberClient);
        final reusedIdentityId = _success(
          await memberDestinations.confirmCatalogDestination(
            tripId: memberTripId,
            cityId: tokyo.cityId,
            countryIso2: 'JP',
            providerPlaceId: providerPlaceId,
          ),
        );
        expect(reusedIdentityId, tokyoIdentityId);
        final memberGateway = RepositoryGlobalTripGateway(
          destinations: memberDestinations,
          trips: memberTripRepository,
        );
        final gatewayStop = _success(
          await memberGateway.upsertStop(
            stopId: null,
            tripId: memberTripId,
            destinationId: reusedIdentityId,
            position: 0,
            localStartDate: '2026-11-01',
            localEndDate: '2026-11-03',
            timezone: tokyo.timezone,
          ),
        );
        expect(gatewayStop.visitKind, 'visit');
        final memberAttachedStops = _success(
          await memberGateway.listStops(memberTripId),
        );
        expect(memberAttachedStops.single.destination?.cityId, tokyo.cityId);
        checks.add({
          'name': 'cross_owner_provider_uuid_reuse_then_gateway_attach',
          'ok': true,
          'providerUuidReused': reusedIdentityId == tokyoIdentityId,
          'preAttachmentMetadataRead': false,
          'gatewayVisitKind': gatewayStop.visitKind,
        });

        final osakaIdentityId = _success(
          await destinations.confirmCatalogDestination(
            tripId: tripId,
            cityId: osaka.cityId,
            countryIso2: 'JP',
          ),
        );
        ownedDestinationIds.add(osakaIdentityId);
        final osakaStop = _success(
          await destinations.upsertStop(
            stopId: null,
            tripId: tripId,
            destinationId: osakaIdentityId,
            position: 1,
            localStartDate: '2026-10-08',
            localEndDate: '2026-10-12',
            timezone: osaka.timezone,
            visitKind: 'visit',
          ),
        );

        final memberInviteToken = _success(
          await tripRepository.createTripInvite(tripId: tripId, role: 'editor'),
        );
        expect(
          _success(
            await memberTripRepository.acceptTripInvite(memberInviteToken),
          ),
          tripId,
        );
        final thirdTripRepository = TripRepository(client: thirdClient);
        final thirdInviteToken = _success(
          await tripRepository.createTripInvite(tripId: tripId, role: 'viewer'),
        );
        expect(
          _success(
            await thirdTripRepository.acceptTripInvite(thirdInviteToken),
          ),
          tripId,
        );
        checks.add({
          'name': 'trip_owner_invites_accepted_members',
          'ok': true,
          'acceptedParticipantCount': 3,
        });
        final listedStops = _success(await destinations.listStops(tripId));
        expect(listedStops.map((stop) => stop.id), [
          tokyoStop.id,
          osakaStop.id,
        ]);
        expect(listedStops.first.destination?.cityId, tokyo.cityId);
        final reordered = _success(
          await destinations.reorderStops(
            tripId: tripId,
            orderedStopIds: [osakaStop.id, tokyoStop.id],
          ),
        );
        expect(reordered.map((stop) => stop.id), [osakaStop.id, tokyoStop.id]);
        checks.add({'name': 'destinations_stops_atomic_reorder', 'ok': true});

        final itinerary = ItineraryRepository(client: ownerClient);
        final unassignedPlace = _success(
          await itinerary.createPlace(
            placeId: const Uuid().v4(),
            tripId: tripId,
            name: 'Unassigned fixture',
            address: '',
            latitude: 35.0,
            longitude: 135.0,
            category: 'etc',
            memo: 'local fixture',
            destinationId: null,
            provider: 'fixture',
            providerPlaceId: 'unassigned-$suffix',
          ),
        );
        final zeroPlace = _success(
          await itinerary.createPlace(
            placeId: const Uuid().v4(),
            tripId: tripId,
            name: 'Explicit zero fixture',
            address: '',
            latitude: 0,
            longitude: 0,
            category: 'etc',
            memo: 'local fixture',
            destinationId: tokyoIdentityId,
            provider: 'fixture',
            providerPlaceId: 'zero-$suffix',
          ),
        );
        ownedPlaceIds.addAll([unassignedPlace.id, zeroPlace.id]);
        expect(unassignedPlace.destinationId, isNull);
        expect([zeroPlace.latitude, zeroPlace.longitude], [0, 0]);
        checks.add({
          'name': 'place_null_destination_and_explicit_zero',
          'ok': true,
        });

        final exactScheduleId = const Uuid().v4();
        final exactSchedule = _success(
          await itinerary.createSchedule(
            scheduleId: exactScheduleId,
            tripId: tripId,
            title: 'Tokyo exact local event',
            description: 'exact fixture memo',
            sortOrder: 0,
            status: 'confirmed',
            placeId: zeroPlace.id,
            stopId: tokyoStop.id,
            localStartDate: '2026-10-04',
            localStartTime: '09:30:00',
            timezone: 'Asia/Tokyo',
            localEndDate: '2026-10-04',
            localEndTime: '11:00:00',
            endTimezone: 'Asia/Tokyo',
          ),
        );
        expect(exactSchedule.startAt, '2026-10-04T00:30:00+00:00');
        expect(exactSchedule.endAt, '2026-10-04T02:00:00+00:00');

        final wishlistId = const Uuid().v4();
        final unknownWishlist = _success(
          await itinerary.createSchedule(
            scheduleId: wishlistId,
            tripId: tripId,
            title: 'Wishlist retained identity',
            description: 'do-not-replace',
            sortOrder: 1,
            status: 'wishlist',
            placeId: unassignedPlace.id,
            localStartDate: null,
            localStartTime: null,
            timezone: null,
            localEndDate: null,
            localEndTime: null,
            endTimezone: null,
          ),
        );
        expect(unknownWishlist.isUndated, isTrue);
        final legacyWorkspace = _success(
          await tripRepository.getTripWorkspace(tripId, includePhotos: false),
        );
        final legacyUndated = legacyWorkspace.schedules.singleWhere(
          (schedule) => schedule.id == wishlistId,
        );
        expect(legacyUndated.startAt, isNull);
        expect(legacyUndated.endAt, isNull);
        expect(legacyUndated.stopId, isNull);
        expect(legacyUndated.departureStopId, isNull);
        expect(legacyUndated.arrivalStopId, isNull);
        expect(legacyUndated.localStartDate, isNull);
        expect(legacyUndated.localStartTime, isNull);
        expect(legacyUndated.timezone, isNull);
        expect(legacyUndated.localEndDate, isNull);
        expect(legacyUndated.localEndTime, isNull);
        expect(legacyUndated.endTimezone, isNull);
        expect(legacyUndated.description, 'do-not-replace');
        expect(legacyUndated.placeId, unassignedPlace.id);
        checks.add({
          'name': 'legacy_workspace_reads_undated_global_schedule',
          'ok': true,
          'nullInstantAndLocalContextPreserved': true,
        });
        final contextualWishlist = _success(
          await itinerary.saveScheduleContext(
            scheduleId: wishlistId,
            tripId: tripId,
            stopId: osakaStop.id,
            localStartDate: '2026-10-09',
            localStartTime: null,
            timezone: 'Asia/Tokyo',
            localEndDate: null,
            localEndTime: null,
            endTimezone: null,
            status: 'wishlist',
          ),
        );
        expect(contextualWishlist.id, wishlistId);
        expect(contextualWishlist.description, 'do-not-replace');
        expect(contextualWishlist.placeId, unassignedPlace.id);
        expect(contextualWishlist.localStartDate, '2026-10-09');
        final scheduleRows = _success(await itinerary.listSchedules(tripId));
        expect(scheduleRows.map((schedule) => schedule.id).toSet(), {
          exactScheduleId,
          wishlistId,
        });
        checks.add({
          'name': 'exact_unknown_and_same_id_wishlist_context',
          'ok': true,
          'exactStartUtc': exactSchedule.startAt,
        });

        final ownStopAttendance = _success(
          await itinerary.setMyStopAttendance(
            stopId: tokyoStop.id,
            status: 'attending',
            joinLocalDate: '2026-10-03',
            joinLocalTime: null,
            leaveLocalDate: '2026-10-07',
            leaveLocalTime: null,
            timezone: 'Asia/Tokyo',
          ),
        );
        _success(
          await itinerary.setMyStopAttendance(
            stopId: osakaStop.id,
            status: 'attending',
            joinLocalDate: '2026-10-08',
            joinLocalTime: null,
            leaveLocalDate: '2026-10-12',
            leaveLocalTime: null,
            timezone: 'Asia/Tokyo',
          ),
        );
        final ownScheduleAttendance = _success(
          await itinerary.setMyScheduleAttendance(
            scheduleId: exactScheduleId,
            status: 'attending',
          ),
        );
        expect(ownStopAttendance.userId, ownerId);
        expect(ownScheduleAttendance.userId, ownerId);
        expect(
          _success(
            await itinerary.listStopAttendance(tokyoStop.id),
          ).single.userId,
          ownerId,
        );
        expect(
          _success(
            await itinerary.listScheduleAttendance(exactScheduleId),
          ).single.userId,
          ownerId,
        );
        checks.add({'name': 'self_stop_and_schedule_attendance', 'ok': true});

        final currency = CurrencyRepository(client: ownerClient);
        final currencyCatalog = _success(await currency.listCurrencies());
        expect(currencyCatalog.any((entry) => entry.code == 'KRW'), isTrue);
        expect(currencyCatalog.any((entry) => entry.code == 'CHF'), isTrue);
        final participantIds = [ownerId, memberId, thirdId]..sort();
        final expenseIds = <String>[];
        for (final fixture in [
          ('CHF', '1600', 160000, [53334, 53333, 53333]),
          ('EUR', '1500', 150000, [50000, 50000, 50000]),
          ('GBP', '1800', 180000, [60000, 60000, 60000]),
        ]) {
          expenseIds.add(
            _success(
              await currency.createExpenseV2(
                ExpenseV2Create(
                  tripId: tripId,
                  scheduleId: exactScheduleId,
                  title: '100 ${fixture.$1} at ${fixture.$2}',
                  originalAmountMinor: BigInt.from(10000),
                  originalCurrency: fixture.$1,
                  baseAmountMinor: BigInt.from(fixture.$3),
                  fx: FxSnapshot.manualActual(rate: fixture.$2),
                  paidBy: ownerId,
                  expenseDate: '2026-10-04',
                  usageType: ExpenseUsageType.shared,
                  participantIds: participantIds,
                  participantAmountsMinor: fixture.$4
                      .map(BigInt.from)
                      .toList(growable: false),
                  idempotencyKey: 'expense-${fixture.$1}-$suffix',
                ),
              ),
            ),
          );
        }
        final summary = _success(await currency.getSummary(tripId));
        expect(summary.confirmedTotalMinor, BigInt.from(490000));
        expect(summary.draftCount, BigInt.zero);
        expect(summary.isComplete, isTrue);
        final ledgers = _success(await currency.listLedgers(tripId));
        expect(ledgers, hasLength(3));
        expect(
          ledgers.map((ledger) => ledger.expenseId).toSet(),
          expenseIds.toSet(),
        );
        expect(
          {
            for (final ledger in ledgers)
              ledger.originalCurrency: [
                ledger.originalAmountMinor.toString(),
                ledger.fx.rate,
                ledger.baseAmountMinor.toString(),
              ],
          },
          {
            'CHF': ['10000', '1600.0', '160000'],
            'EUR': ['10000', '1500.0', '150000'],
            'GBP': ['10000', '1800.0', '180000'],
          },
        );
        final participantRows = await ownerClient
            .from('expense_participants')
            .select('user_id,expense_participant_minor(amount_minor)')
            .inFilter('expense_id', expenseIds)
            .order('user_id');
        expect(participantRows, hasLength(9));
        final participantTotals = <String, BigInt>{};
        for (final row in participantRows) {
          final userId = row['user_id'] as String;
          participantTotals.update(
            userId,
            (total) => total + BigInt.parse(_participantMinor(row)),
            ifAbsent: () => BigInt.parse(_participantMinor(row)),
          );
        }
        expect(participantTotals.keys.toList()..sort(), participantIds);
        expect(
          participantIds.map((id) => participantTotals[id].toString()).toList(),
          ['163334', '163333', '163333'],
        );
        checks.add({
          'name': 'three_currency_actual_rates_uuid_ordered_split',
          'ok': true,
          'acceptedParticipantCount': 3,
          'formula': '100 CHF * 1600 + 100 EUR * 1500 + 100 GBP * 1800',
          'confirmedTotalMinor': '490000',
          'uuidOrderedParticipantTotalsMinor': ['163334', '163333', '163333'],
        });

        final visits = PersonalVisitRepository(client: ownerClient);
        final memberVisits = PersonalVisitRepository(client: memberClient);
        final manualJourneyId = _success(
          await visits.createManualVisit(
            title: 'Manual Japan fixture',
            period: PersonalVisitPeriod.month(
              startMonth: DateTime(2025, 3),
              endMonth: DateTime(2025, 3),
            ),
            destinations: [
              PersonalVisitDestinationInput(
                countryIso2: 'JP',
                cityId: tokyo.cityId,
              ),
              const PersonalVisitDestinationInput(countryIso2: 'KR'),
            ],
            idempotencyKey: 'manual-$suffix',
          ),
        );
        ownedJourneyIds.add(manualJourneyId);
        expect(_success(await memberVisits.listJourneys()), isEmpty);
        expect(_success(await memberVisits.listAllDestinations()), isEmpty);
        expect(_success(await memberVisits.getSummary()).journeyCount, 0);
        final importedJourneyId = _success(
          await visits.importConfirmedTripVisit(
            tripId: tripId,
            stopIds: [tokyoStop.id, osakaStop.id],
            idempotencyKey: 'import-$suffix',
          ),
        );
        ownedJourneyIds.add(importedJourneyId);
        final journeys = _success(await visits.listJourneys());
        expect(journeys, hasLength(2));
        expect(
          journeys.any((journey) => journey.id == manualJourneyId),
          isTrue,
        );
        expect(
          journeys
              .firstWhere((journey) => journey.id == importedJourneyId)
              .isImported,
          isTrue,
        );
        expect(
          _success(await visits.listDestinations(importedJourneyId)),
          hasLength(2),
        );
        final visitSummary = _success(await visits.getSummary());
        expect(visitSummary.journeyCount, 2);
        expect(
          visitSummary.countries
              .firstWhere((country) => country.countryIso2 == 'JP')
              .visitCount,
          2,
        );
        expect(_success(await visits.deleteVisit(manualJourneyId)), isTrue);
        ownedJourneyIds.remove(manualJourneyId);
        expect(_success(await visits.listJourneys()), hasLength(1));
        expect(_success(await visits.deleteVisit(importedJourneyId)), isTrue);
        ownedJourneyIds.remove(importedJourneyId);
        expect(_success(await visits.listJourneys()), isEmpty);
        checks.add({
          'name': 'personal_manual_import_delete_owner_isolation',
          'ok': true,
          'ownerJourneyCountBeforeDelete': 2,
          'memberJourneyCount': 0,
        });
      } catch (error, stackTrace) {
        testFailure = error;
        testFailureTrace = stackTrace;
        evidence['result'] = 'failed';
        evidence['failure'] = _sanitizeFailure(error);
      } finally {
        final cleanup = <String, Object?>{};
        evidence['cleanup'] = cleanup;
        try {
          if (serviceClient != null) {
            for (final journeyId in ownedJourneyIds.reversed) {
              await serviceClient
                  .from('personal_visit_journeys')
                  .delete()
                  .eq('id', journeyId);
            }
            for (final tripId in ownedTripIds.reversed) {
              await serviceClient.from('trips').delete().eq('id', tripId);
            }
            for (final destinationId in ownedDestinationIds.reversed) {
              await serviceClient
                  .from('destination_identities')
                  .delete()
                  .eq('id', destinationId);
            }

            cleanup['visitResidue'] = await _countIds(
              serviceClient,
              'personal_visit_journeys',
              ownedJourneyIds,
            );
            cleanup['placeResidue'] = await _countIds(
              serviceClient,
              'places',
              ownedPlaceIds,
            );
            cleanup['tripResidue'] = await _countIds(
              serviceClient,
              'trips',
              ownedTripIds,
            );
            cleanup['destinationResidue'] = await _countIds(
              serviceClient,
              'destination_identities',
              ownedDestinationIds,
            );

            for (final userId in ownedUserIds.reversed) {
              await serviceClient.auth.admin.deleteUser(userId);
            }
            cleanup['profileResidue'] = await _countIds(
              serviceClient,
              'profiles',
              ownedUserIds,
            );
            cleanup['deletedUsers'] = ownedUserIds.length;
            cleanup['zeroResidue'] =
                cleanup['visitResidue'] == 0 &&
                cleanup['placeResidue'] == 0 &&
                cleanup['tripResidue'] == 0 &&
                cleanup['destinationResidue'] == 0 &&
                cleanup['profileResidue'] == 0;
          }
        } catch (cleanupError) {
          cleanup['zeroResidue'] = false;
          cleanup['failure'] = _sanitizeFailure(cleanupError);
          testFailure ??= cleanupError;
          testFailureTrace ??= StackTrace.current;
        }

        if (testFailure == null && cleanup['zeroResidue'] != true) {
          testFailure = TestFailure('cleanup did not prove zero residue');
          testFailureTrace = StackTrace.current;
        }
        evidence['result'] ??= 'passed';
        evidence['completedAt'] = DateTime.now().toUtc().toIso8601String();
        await _writeEvidence(evidence);
        for (final client in clients.reversed) {
          client.dispose();
        }
      }

      if (testFailure != null) {
        Error.throwWithStackTrace(testFailure, testFailureTrace!);
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

T _success<T>(Result<T, Exception> result) => result.when(
  success: (value) => value,
  failure: (error) => throw TestFailure('expected success: $error'),
);

SupabaseClient _client(Uri apiUri, String key) => SupabaseClient(
  apiUri.toString(),
  key,
  authOptions: const AuthClientOptions(
    authFlowType: AuthFlowType.implicit,
    autoRefreshToken: false,
  ),
);

final class _LocalStatus {
  const _LocalStatus(this.values);
  final Map<String, String> values;

  String required(String key) {
    final value = values[key];
    if (value == null || value.isEmpty) {
      throw StateError('local Supabase status omitted $key');
    }
    return value;
  }
}

Future<_LocalStatus> _readLocalStatus(String workdir) async {
  final result = await Process.run('supabase', [
    'status',
    '--output',
    'env',
  ], workingDirectory: workdir);
  if (result.exitCode != 0) {
    throw StateError('local Supabase status failed (${result.exitCode})');
  }
  final values = <String, String>{};
  for (final line in const LineSplitter().convert(result.stdout as String)) {
    final separator = line.indexOf('=');
    if (separator <= 0) continue;
    final key = line.substring(0, separator);
    var value = line.substring(separator + 1).trim();
    if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
      value = value.substring(1, value.length - 1);
    }
    values[key] = value;
  }
  return _LocalStatus(values);
}

Future<void> _requireLoopbackApi(Uri apiUri) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(apiUri.resolve('/rest/v1/'));
    final response = await request.close();
    await response.drain<void>();
    if (response.statusCode < 200 || response.statusCode >= 500) {
      throw StateError('local API status was ${response.statusCode}');
    }
  } finally {
    client.close(force: true);
  }
}

String _participantMinor(Map<String, dynamic> row) {
  final relation = row['expense_participant_minor'];
  final minor = switch (relation) {
    Map() => relation['amount_minor'],
    List() when relation.length == 1 =>
      (relation.single as Map)['amount_minor'],
    _ => throw FormatException('unexpected participant minor relation'),
  };
  return minor.toString();
}

Future<int> _countIds(
  SupabaseClient client,
  String table,
  List<String> ids,
) async {
  if (ids.isEmpty) return 0;
  final rows = await client.from(table).select('id').inFilter('id', ids);
  return rows.length;
}

Future<void> _writeEvidence(Map<String, Object?> evidence) async {
  final directoryPath = Platform.environment['MOYEO_CLIENT_HTTP_EVIDENCE_DIR'];
  if (directoryPath == null || directoryPath.isEmpty) return;
  final directory = Directory(directoryPath);
  await directory.create(recursive: true);
  final file = File('${directory.path}/client-http-result.json');
  const encoder = JsonEncoder.withIndent('  ');
  await file.writeAsString('${encoder.convert(evidence)}\n', flush: true);
}

String _sanitizeFailure(Object error) {
  final text = error.toString();
  return text
      .replaceAll(RegExp(r'eyJ[A-Za-z0-9._-]+'), '<redacted-token>')
      .replaceAll(
        RegExp(r'sb_(?:secret|publishable)_[A-Za-z0-9_-]+'),
        '<redacted-key>',
      )
      .replaceAll(
        RegExp(r'omo-client-[^@\s]+@example\.test'),
        '<redacted-email>',
      );
}

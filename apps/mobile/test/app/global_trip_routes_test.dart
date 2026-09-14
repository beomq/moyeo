import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/app/global_trip_routes.dart';

void main() {
  test('global feature routes match their intended screens and identities', () {
    // Given the same root and workspace composition used by the application.
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
        ...globalTripRoutes(),
        GoRoute(
          path: '/trips/:tripId',
          builder: (_, _) => const SizedBox.shrink(),
          routes: tripGlobalFeatureRoutes(),
        ),
      ],
    );
    addTearDown(router.dispose);
    final expected = {
      '/global-trips/new': 'global-trip-create',
      '/visits': 'personal-history',
      '/visits/new': 'past-travel-mode',
      '/visits/new/quick': 'quick-visit-create',
      '/visits/new/detailed': 'detailed-visit-bulk-create',
      '/visits/quick/city-1': 'quick-visit-edit',
      '/visits/quick/city-1/date': 'quick-visit-convert',
      '/visits/edit/journey-1': 'manual-visit-edit',
      '/visits/map': 'personal-visit-map',
      '/visits/country/CH': 'personal-visit-country',
      '/visits/share': 'personal-visit-share',
      '/trips/trip-1/route': 'trip-route-editor',
      '/trips/trip-1/itinerary': 'global-itinerary',
      '/trips/trip-1/attendance': 'partial-attendance',
      '/trips/trip-1/visits/import': 'confirmed-visit-import',
    };

    // When each actual feature location is resolved.
    for (final entry in expected.entries) {
      final match = router.configuration.findMatch(Uri.parse(entry.key));

      // Then it reaches the intended named route, preserving path identity.
      expect(match.isError, isFalse, reason: entry.key);
      expect(
        match.matches.last.route,
        isA<GoRoute>().having((route) => route.name, 'name', entry.value),
      );
      if (entry.key.contains('/trip-1/')) {
        expect(match.pathParameters['tripId'], 'trip-1');
      }
      if (entry.key.contains('/journey-1')) {
        expect(match.pathParameters['journeyId'], 'journey-1');
      }
      if (entry.key.contains('/city-1')) {
        expect(match.pathParameters['cityId'], 'city-1');
      }
    }
  });
}

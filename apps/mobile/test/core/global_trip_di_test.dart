import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/personal_visit_repository.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('global trip repositories resolve as application singletons', () async {
    // Given a fresh application container and a client without a session.
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.supabase.co',
      publishableKey: 'fixture-publishable-key',
    );
    addTearDown(() async {
      await sl.reset();
      await Supabase.instance.dispose();
    });

    // When application dependencies are registered.
    await initDI();

    // Then every global feature resolves the same repository instance.
    expect(sl<DestinationRepository>(), same(sl<DestinationRepository>()));
    expect(sl<ItineraryRepository>(), same(sl<ItineraryRepository>()));
    expect(sl<CurrencyRepository>(), same(sl<CurrencyRepository>()));
    expect(sl<PersonalVisitRepository>(), same(sl<PersonalVisitRepository>()));
    expect(sl<WorldGeometryRepository>(), same(sl<WorldGeometryRepository>()));
  });
}

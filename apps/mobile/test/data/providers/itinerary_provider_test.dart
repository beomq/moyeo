import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/providers/itinerary_provider.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('itineraryProvider resolves the repository registered in sl', () async {
    await sl.reset();
    addTearDown(sl.reset);
    final client = SupabaseClient('http://test.invalid', 'test-key');
    addTearDown(client.dispose);
    final repository = ItineraryRepository(client: client);
    sl.registerSingleton<ItineraryRepository>(repository);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(itineraryProvider), same(repository));
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';

final itineraryProvider = Provider<ItineraryRepository>((ref) {
  return sl<ItineraryRepository>();
});

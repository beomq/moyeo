import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';

final destinationProvider = Provider<DestinationRepository>((ref) {
  return sl<DestinationRepository>();
});

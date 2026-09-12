import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/providers/destination_provider.dart';
import 'package:moyeo/data/providers/personal_visit_provider.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';

final worldGeometryRepositoryProvider = Provider<WorldGeometryRepository>(
  (ref) => sl<WorldGeometryRepository>(),
);

/// Override this seam in tests. Production reads only the confirmed personal
/// ledger and the read-only country catalog.
final visitMapGatewayProvider = Provider<VisitMapGateway>((ref) {
  final visits = ref.watch(personalVisitRepositoryProvider);
  final destinations = ref.watch(destinationProvider);
  return VisitMapGateway(
    getSummary: visits.getSummary,
    listAllDestinations: visits.listAllDestinations,
    listCountries: destinations.listCountries,
  );
});

class VisitMapGateway {
  const VisitMapGateway({
    required this.getSummary,
    required this.listAllDestinations,
    required this.listCountries,
  });

  final Future<Result<PersonalVisitSummary, Exception>> Function() getSummary;
  final Future<Result<List<PersonalVisitDestination>, Exception>> Function()
  listAllDestinations;
  final Future<Result<List<CountryOption>, Exception>> Function() listCountries;
}

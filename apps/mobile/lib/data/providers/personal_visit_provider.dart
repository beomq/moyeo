import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/personal_visit_repository.dart';

final personalVisitRepositoryProvider = Provider<PersonalVisitRepository>(
  (ref) => sl<PersonalVisitRepository>(),
);

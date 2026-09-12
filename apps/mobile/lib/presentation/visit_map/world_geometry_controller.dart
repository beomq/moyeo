import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';

enum WorldGeometryLoadStatus { loading, data, error }

@immutable
class WorldGeometryState {
  const WorldGeometryState({
    this.status = WorldGeometryLoadStatus.loading,
    this.countries = const [],
    this.errorMessage,
  });

  final WorldGeometryLoadStatus status;
  final List<WorldCountryGeometry> countries;
  final String? errorMessage;
}

final worldGeometryControllerProvider =
    AutoDisposeNotifierProvider<WorldGeometryController, WorldGeometryState>(
      WorldGeometryController.new,
    );

class WorldGeometryController extends AutoDisposeNotifier<WorldGeometryState> {
  var _request = 0;
  var _disposed = false;

  @override
  WorldGeometryState build() {
    ref.onDispose(() {
      _disposed = true;
      _request++;
    });
    Future.microtask(load);
    return const WorldGeometryState();
  }

  Future<void> load() async {
    final request = ++_request;
    if (_disposed) return;
    state = const WorldGeometryState();
    final result =
        await ref.read(worldGeometryRepositoryProvider).loadCountries();
    if (_disposed || request != _request) return;
    result.when(
      success: (countries) {
        if (_disposed || request != _request) return;
        state = WorldGeometryState(
          status: WorldGeometryLoadStatus.data,
          countries: countries,
        );
      },
      failure: (_) {
        if (_disposed || request != _request) return;
        state = const WorldGeometryState(
          status: WorldGeometryLoadStatus.error,
          errorMessage: '지도 윤곽을 불러오지 못했어요.',
        );
      },
    );
  }
}

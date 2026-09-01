import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

class AppleProfileNameRecord {
  const AppleProfileNameRecord({required this.name});

  final String? name;

  @override
  bool operator ==(Object other) =>
      other is AppleProfileNameRecord && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

class AppleProfileNameCompareAndSet {
  const AppleProfileNameCompareAndSet({
    required this.userId,
    required this.observedName,
    required this.replacement,
  });

  final String? observedName;
  final String replacement;
  final String userId;

  @override
  bool operator ==(Object other) =>
      other is AppleProfileNameCompareAndSet &&
      other.userId == userId &&
      other.observedName == observedName &&
      other.replacement == replacement;

  @override
  int get hashCode => Object.hash(userId, observedName, replacement);
}

abstract interface class AppleProfileNameStore {
  Future<bool> compareAndSetName(AppleProfileNameCompareAndSet command);

  Future<AppleProfileNameRecord?> readProfileName(String userId);
}

class SupabaseAppleProfileNameStore implements AppleProfileNameStore {
  SupabaseAppleProfileNameStore(this._client);

  final SupabaseClient _client;

  @override
  Future<bool> compareAndSetName(AppleProfileNameCompareAndSet command) async {
    try {
      final updated = switch (command.observedName) {
        null =>
          await _client
              .from('profiles')
              .update({'name': command.replacement})
              .eq('id', command.userId)
              .isFilter('name', null)
              .select('id')
              .maybeSingle(),
        final String rawName =>
          await _client
              .from('profiles')
              .update({'name': command.replacement})
              .eq('id', command.userId)
              .eq('name', rawName)
              .select('id')
              .maybeSingle(),
      };
      return updated != null;
    } on PostgrestException catch (error) {
      if (_isZeroRowCompareAndSetMiss(error)) {
        return false;
      }
      rethrow;
    }
  }

  bool _isZeroRowCompareAndSetMiss(PostgrestException error) {
    final details = error.details;
    if (error.code == 'PGRST116' && _isZeroRowDetails(details)) {
      return true;
    }
    if (error.code != '406') {
      return false;
    }
    try {
      final response = jsonDecode(error.message);
      if (response is! Map) {
        return false;
      }
      final responseDetails = response['details'];
      return response['code'] == 'PGRST116' &&
          _isZeroRowDetails(responseDetails);
    } on FormatException {
      return false;
    }
  }

  bool _isZeroRowDetails(Object? details) =>
      details == 'Results contain 0 rows' ||
      details == 'The result contains 0 rows';

  @override
  Future<AppleProfileNameRecord?> readProfileName(String userId) async {
    final profile =
        await _client
            .from('profiles')
            .select('id,name')
            .eq('id', userId)
            .maybeSingle();
    if (profile == null) {
      return null;
    }
    return switch (profile['name']) {
      null => const AppleProfileNameRecord(name: null),
      String name => AppleProfileNameRecord(name: name),
      _ => throw const FormatException('Invalid profile name response'),
    };
  }
}

enum AppleProfileNameWriteOutcome {
  filled,
  preservedNonBlank,
  preservedConcurrentWrite,
  skippedNoAppleName,
  skippedProfileMissingOrInvisible,
  warningReadFailed,
  warningWriteFailed,
  warningReconcileMissingOrInvisible,
  warningReconcileStillBlank,
  warningReconcileFailed,
}

class AppleProfileNameWriter {
  AppleProfileNameWriter({
    required AppleProfileNameStore store,
    Duration reconciliationTimeout = const Duration(seconds: 5),
  }) : _reconciliationTimeout = reconciliationTimeout,
       _store = store;

  final Duration _reconciliationTimeout;
  final AppleProfileNameStore _store;

  Future<AppleProfileNameWriteOutcome> writeNameIfMissing({
    required String userId,
    String? givenName,
    String? familyName,
  }) async {
    final appleName = _composeAppleName(givenName, familyName);
    if (appleName == null) {
      return AppleProfileNameWriteOutcome.skippedNoAppleName;
    }

    AppleProfileNameRecord? profile;
    try {
      profile = await _store.readProfileName(userId);
    } catch (_) {
      return AppleProfileNameWriteOutcome.warningReadFailed;
    }
    if (profile == null) {
      return AppleProfileNameWriteOutcome.skippedProfileMissingOrInvisible;
    }

    final existingName = profile.name;
    if (existingName != null && existingName.trim().isNotEmpty) {
      return AppleProfileNameWriteOutcome.preservedNonBlank;
    }

    final command = AppleProfileNameCompareAndSet(
      userId: userId,
      observedName: existingName,
      replacement: appleName,
    );
    final wasFilled = await _compareAndSet(command);
    if (wasFilled == null) {
      return AppleProfileNameWriteOutcome.warningWriteFailed;
    }
    if (wasFilled) {
      return AppleProfileNameWriteOutcome.filled;
    }
    return _reconcileAfterMiss(userId);
  }

  String? _composeAppleName(String? givenName, String? familyName) {
    final names = <String>[];
    final trimmedGivenName = givenName?.trim();
    final trimmedFamilyName = familyName?.trim();
    if (trimmedGivenName != null && trimmedGivenName.isNotEmpty) {
      names.add(trimmedGivenName);
    }
    if (trimmedFamilyName != null && trimmedFamilyName.isNotEmpty) {
      names.add(trimmedFamilyName);
    }
    return names.isEmpty ? null : names.join(' ');
  }

  Future<bool?> _compareAndSet(AppleProfileNameCompareAndSet command) async {
    try {
      return await _store.compareAndSetName(command);
    } catch (_) {
      return null;
    }
  }

  Future<AppleProfileNameWriteOutcome> _reconcileAfterMiss(
    String userId,
  ) async {
    try {
      final profile = await _store
          .readProfileName(userId)
          .timeout(_reconciliationTimeout);
      if (profile == null) {
        return AppleProfileNameWriteOutcome.warningReconcileMissingOrInvisible;
      }
      final name = profile.name;
      return name != null && name.trim().isNotEmpty
          ? AppleProfileNameWriteOutcome.preservedConcurrentWrite
          : AppleProfileNameWriteOutcome.warningReconcileStillBlank;
    } catch (_) {
      return AppleProfileNameWriteOutcome.warningReconcileFailed;
    }
  }
}

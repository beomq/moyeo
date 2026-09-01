import 'dart:convert';
import 'dart:io';

const _pendingStatus = 'CODE_COMPLETE_USER_GATES_PENDING';
const _verifiedStatus = 'EXTERNAL_GATES_VERIFIED';
const _defaultStatus = 'docs/release/apple-sign-in.status.json';
const _defaultChecklist = 'docs/release/apple-sign-in.md';

const _gateDefinitions = <_GateDefinition>[
  _GateDefinition(
    'apple_app_id_capability',
    'Sign in with Apple capability is enabled for the production App ID',
    'owner_console',
  ),
  _GateDefinition(
    'distribution_provisioning_profile',
    'Distribution provisioning profile contains com.apple.developer.applesignin = [Default]',
    'owner_signing',
  ),
  _GateDefinition(
    'supabase_apple_provider',
    'Apple provider is enabled for the production Supabase project',
    'owner_console',
  ),
  _GateDefinition(
    'signed_release_ipa',
    'Release IPA app and embedded profile pass the local Apple entitlement verifier',
    'owner_artifact',
  ),
  _GateDefinition(
    'first_authorization_hide_my_email',
    'First authorization succeeds with Hide My Email and creates no leaked identifier',
    'owner_device',
  ),
  _GateDefinition(
    'returning_authorization_profile_preservation',
    'Returning authorization succeeds without replacing the existing profile name',
    'owner_device',
  ),
  _GateDefinition(
    'cancel_flow',
    'Apple authorization cancellation returns to idle without error or navigation',
    'owner_device',
  ),
  _GateDefinition(
    'single_router_redirect',
    'A completed sign-in causes exactly one router redirect',
    'agent_automated_and_owner_device',
  ),
  _GateDefinition(
    'google_kakao_regression',
    'Google and Kakao sign-in still complete through the auth router',
    'agent_automated_and_owner_device',
  ),
  _GateDefinition(
    'app_store_agreements',
    'Apple Developer and App Store agreements required for release are active',
    'owner_console',
  ),
];

void main(List<String> arguments) {
  try {
    final invocation = _Invocation.parse(arguments);
    final result = _verify(invocation);
    stdout.writeln(
      jsonEncode(<String, Object?>{
        'ok': true,
        'status': result.status,
        'gates': _gateDefinitions.length,
        'verified': result.verified,
        'pending': _gateDefinitions.length - result.verified,
        'source': result.isExternal ? 'owner_contract' : 'local',
      }),
    );
  } on _StatusFailure catch (error) {
    stderr.writeln(
      jsonEncode(<String, Object?>{'ok': false, 'error': error.code}),
    );
    exitCode = 1;
  } on FormatException {
    stderr.writeln(
      jsonEncode(<String, Object?>{'ok': false, 'error': 'usage_error'}),
    );
    exitCode = 64;
  } on FileSystemException {
    stderr.writeln(
      jsonEncode(<String, Object?>{'ok': false, 'error': 'missing_input'}),
    );
    exitCode = 1;
  }
}

_StatusResult _verify(_Invocation invocation) {
  final statusText = _readRegularFile(invocation.status, 'missing_status');
  final checklistText = _readRegularFile(
    invocation.checklist,
    'missing_checklist',
  );
  _rejectSecretShapes(statusText);
  _rejectSecretShapes(checklistText);
  _verifyChecklist(checklistText);

  Object? decoded;
  try {
    decoded = jsonDecode(statusText);
  } on FormatException {
    throw const _StatusFailure('invalid_status_json');
  }
  _require(decoded is Map<String, Object?>, 'invalid_status_shape');
  final status = decoded! as Map<String, Object?>;
  _require(
    _hasExactKeys(status, const <String>{'schemaVersion', 'status', 'gates'}) &&
        status['schemaVersion'] == 1 &&
        status['gates'] is List<Object?>,
    'invalid_status_shape',
  );
  final gates = status['gates']! as List<Object?>;
  _require(gates.length == _gateDefinitions.length, 'gate_count');

  var verified = 0;
  final ids = <String>{};
  for (var index = 0; index < gates.length; index++) {
    final rawGate = gates[index];
    _require(rawGate is Map<String, Object?>, 'gate_shape');
    final gate = rawGate! as Map<String, Object?>;
    _require(
      _hasExactKeys(gate, const <String>{
        'id',
        'description',
        'authority',
        'status',
        'evidence',
        'verifiedAt',
      }),
      'gate_shape',
    );
    final expected = _gateDefinitions[index];
    _require(
      gate['id'] == expected.id &&
          ids.add(expected.id) &&
          gate['description'] == expected.description &&
          gate['authority'] == expected.authority,
      'gate_identity_or_order',
    );
    switch (gate['status']) {
      case 'pending':
        _require(
          gate['evidence'] == null && gate['verifiedAt'] == null,
          'pending_gate_has_evidence',
        );
      case 'verified':
        verified++;
        _verifyExternalGate(invocation, gate, expected);
      default:
        throw const _StatusFailure('gate_status');
    }
  }

  final expectedStatus =
      verified == _gateDefinitions.length ? _verifiedStatus : _pendingStatus;
  _require(status['status'] == expectedStatus, 'top_level_status');
  final external = verified > 0;
  if (external) {
    _require(
      _isNoFollowFileUnderOwnerGates(invocation.status, invocation.attemptRoot),
      'owner_status_must_be_external',
    );
  }
  return _StatusResult(
    status: expectedStatus,
    verified: verified,
    isExternal: external,
  );
}

void _verifyExternalGate(
  _Invocation invocation,
  Map<String, Object?> gate,
  _GateDefinition expected,
) {
  _require(expected.authority.contains('owner'), 'non_owner_authority');
  final evidence = gate['evidence'];
  final verifiedAt = gate['verifiedAt'];
  _require(evidence is String && verifiedAt is String, 'verified_gate_shape');
  _require(_isUtcRfc3339(verifiedAt as String), 'verified_at');
  _require(
    _isNoFollowEvidence(evidence as String, invocation.attemptRoot),
    'evidence_path',
  );
}

void _verifyChecklist(String markdown) {
  final pattern = RegExp(
    r'^- \[(?: |x)\] `([^`]+)` \| (.*?) \| authority: `([^`]+)`$',
    multiLine: true,
  );
  final entries = pattern.allMatches(markdown).toList(growable: false);
  _require(entries.length == _gateDefinitions.length, 'checklist_gate_count');
  final ids = <String>{};
  for (var index = 0; index < entries.length; index++) {
    final entry = entries[index];
    final expected = _gateDefinitions[index];
    _require(
      entry.group(1) == expected.id &&
          ids.add(expected.id) &&
          entry.group(2) == expected.description &&
          entry.group(3) == expected.authority,
      'checklist_identity_or_order',
    );
  }
}

bool _isUtcRfc3339(String value) {
  if (!RegExp(
    r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?Z$',
  ).hasMatch(value)) {
    return false;
  }
  return DateTime.tryParse(value)?.isUtc ?? false;
}

bool _isNoFollowEvidence(String relative, String? attemptRoot) {
  if (attemptRoot == null ||
      relative.startsWith('/') ||
      relative.contains('\\')) {
    return false;
  }
  final segments = relative.split('/');
  if (segments.length < 2 ||
      segments.first != 'owner-gates' ||
      segments.any(
        (segment) => segment.isEmpty || segment == '.' || segment == '..',
      )) {
    return false;
  }
  final root = _canonicalDirectory(attemptRoot);
  final path =
      '$root${Platform.pathSeparator}${segments.join(Platform.pathSeparator)}';
  return _walkNoFollow(root, path, requireNonEmptyFile: true);
}

bool _isNoFollowFileUnderOwnerGates(String path, String? attemptRoot) {
  if (attemptRoot == null) return false;
  final root = _canonicalDirectory(attemptRoot);
  final ownerRoot = '$root${Platform.pathSeparator}owner-gates';
  final absolute = File(path).absolute.path;
  if (absolute != ownerRoot &&
      !absolute.startsWith('$ownerRoot${Platform.pathSeparator}')) {
    return false;
  }
  return _walkNoFollow(root, absolute, requireNonEmptyFile: true);
}

bool _walkNoFollow(
  String canonicalRoot,
  String absolutePath, {
  required bool requireNonEmptyFile,
}) {
  final rootPrefix = '$canonicalRoot${Platform.pathSeparator}';
  if (!absolutePath.startsWith(rootPrefix)) return false;
  final relative = absolutePath.substring(rootPrefix.length);
  final segments = relative.split(Platform.pathSeparator);
  var current = canonicalRoot;
  for (var index = 0; index < segments.length; index++) {
    final segment = segments[index];
    if (segment.isEmpty || segment == '.' || segment == '..') return false;
    current = '$current${Platform.pathSeparator}$segment';
    final type = FileSystemEntity.typeSync(current, followLinks: false);
    if (type == FileSystemEntityType.link) return false;
    final finalSegment = index == segments.length - 1;
    if (finalSegment) {
      if (type != FileSystemEntityType.file) return false;
      return !requireNonEmptyFile || File(current).lengthSync() > 0;
    }
    if (type != FileSystemEntityType.directory) return false;
  }
  return false;
}

String _canonicalDirectory(String path) {
  _require(
    FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.directory,
    'missing_attempt_root',
  );
  return Directory(path).absolute.path;
}

void _rejectSecretShapes(String input) {
  final forbidden = <RegExp>[
    RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----'),
    RegExp(r'\bBearer\s+\S+', caseSensitive: false),
    RegExp(
      r'\b(?:token|secret|password|private[_ -]?key|credential)\b\s*[:=]\s*\S+',
      caseSensitive: false,
    ),
  ];
  _require(
    !forbidden.any((pattern) => pattern.hasMatch(input)),
    'secret_shape',
  );
}

String _readRegularFile(String path, String code) {
  _require(
    FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.file,
    code,
  );
  final file = File(path);
  _require(file.lengthSync() <= 256 * 1024, 'input_too_large');
  return file.readAsStringSync();
}

bool _hasExactKeys(Map<String, Object?> value, Set<String> keys) {
  return value.length == keys.length && value.keys.toSet().containsAll(keys);
}

void _require(bool condition, String code) {
  if (!condition) throw _StatusFailure(code);
}

final class _Invocation {
  const _Invocation({
    required this.status,
    required this.checklist,
    required this.attemptRoot,
  });

  static _Invocation parse(List<String> arguments) {
    final values = <String, String>{};
    for (var index = 0; index < arguments.length; index += 2) {
      if (index + 1 >= arguments.length) throw const FormatException();
      final option = arguments[index];
      if (!const <String>{
            '--status',
            '--checklist',
            '--attempt-root',
          }.contains(option) ||
          values.containsKey(option) ||
          arguments[index + 1].isEmpty) {
        throw const FormatException();
      }
      values[option] = arguments[index + 1];
    }
    return _Invocation(
      status: values['--status'] ?? _defaultStatus,
      checklist: values['--checklist'] ?? _defaultChecklist,
      attemptRoot: values['--attempt-root'],
    );
  }

  final String status;
  final String checklist;
  final String? attemptRoot;
}

final class _GateDefinition {
  const _GateDefinition(this.id, this.description, this.authority);

  final String id;
  final String description;
  final String authority;
}

final class _StatusResult {
  const _StatusResult({
    required this.status,
    required this.verified,
    required this.isExternal,
  });

  final String status;
  final int verified;
  final bool isExternal;
}

final class _StatusFailure implements Exception {
  const _StatusFailure(this.code);

  final String code;
}

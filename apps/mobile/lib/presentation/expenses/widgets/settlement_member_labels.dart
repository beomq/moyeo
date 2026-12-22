import 'package:moyeo/data/models/trip_models.dart';

/// Labels belong to the displayed workspace, never to a payment command.
class SettlementMemberLabels {
  static final _cache = Expando<SettlementMemberLabels>();

  factory SettlementMemberLabels.of(TripWorkspace workspace) =>
      _cache[workspace] ??= SettlementMemberLabels._(workspace.members);

  SettlementMemberLabels._(List<TripMember> members) {
    final groups = <String, List<String>>{};
    for (final member in members) {
      if (member.status != 'accepted') continue;
      (groups[member.name.trim()] ??= []).add(member.id);
    }
    // A literal name such as "동행인 (1)" takes priority over any suffix.
    final reserved = groups.keys.toSet();
    const fallback = '이름 없는 동행인';
    final numbered = <String, List<String>>{};
    for (final group in groups.entries) {
      final name = group.key.isEmpty ? fallback : group.key;
      final ids = group.value;
      if (ids.length == 1 && (group.key.isNotEmpty || reserved.add(name))) {
        _names[ids.single] = name;
      } else {
        (numbered[name] ??= []).addAll(ids);
      }
    }
    for (final group in numbered.entries) {
      final ids = group.value..sort();
      var suffix = 1;
      for (final id in ids) {
        String label;
        do {
          label = '${group.key} (${suffix++})';
        } while (!reserved.add(label));
        _names[id] = label;
      }
    }
  }

  final _names = <String, String>{};
  bool contains(String? id) => _names.containsKey(id);
  String label(String? id, {String fallback = '이전 동행인'}) =>
      _names[id] ?? fallback;
}

import 'dart:convert';

import 'package:moyeo/data/models/trip_models.dart';

class TripMemberAccess {
  final String? currentUserId;
  final TripMember member;

  const TripMemberAccess({required this.currentUserId, required this.member});

  String get role => member.role;
  bool get isOwner => role == 'owner';
  bool get isViewer => role == 'viewer';
}

TripMemberAccess resolveTripMemberAccess(
  TripWorkspace workspace,
  String? currentUserId,
) {
  final member = workspace.members.firstWhere(
    (item) => item.id == currentUserId,
    orElse:
        () => TripMember(
          id: currentUserId ?? '',
          name: '사용자',
          role: 'viewer',
          status: 'accepted',
        ),
  );

  return TripMemberAccess(currentUserId: currentUserId, member: member);
}

String resolveTripTreasurerId(TripWorkspace workspace) {
  try {
    if (workspace.trip.description.startsWith('{')) {
      final parsed = jsonDecode(workspace.trip.description);
      final treasurerId = parsed['treasurerId'] as String?;
      if (treasurerId != null && treasurerId.isNotEmpty) {
        return treasurerId;
      }
    }
  } catch (_) {}

  final owner = workspace.members.firstWhere(
    (member) => member.role == 'owner',
    orElse:
        () =>
            workspace.members.isNotEmpty
                ? workspace.members.first
                : const TripMember(
                  id: '',
                  name: '',
                  role: 'owner',
                  status: 'accepted',
                ),
  );
  return owner.id;
}

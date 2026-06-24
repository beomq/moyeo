import 'dart:convert';

import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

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
  final memo = WorkspaceMemo(workspace);
  final member = memo.memberOrViewer(currentUserId);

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

  final memo = WorkspaceMemo(workspace);
  final owner =
      memo.owner ??
      (workspace.members.isNotEmpty ? workspace.members.first : null);
  return owner?.id ?? '';
}

import 'dart:math' as math;

import '../../../../data/models/trip_models.dart';
import 'trip_workspace_state.dart';

/// {@template workspace_memo}
/// A workspace-scoped memoization helper for O(1) lookups used by schedule and
/// wishlist cards.
///
/// There is no static cache. Each [WorkspaceMemo] is constructed directly from
/// a [TripWorkspace] and should be obtained from a lifecycle-bound provider or
/// passed down the widget tree. When the underlying workspace changes, a new
/// memo must be created so that the O(1) index maps reflect the latest data.
///
/// Providers and viewmodels that build [TripWorkspace] must replace the list
/// fields (`schedules`, `places`, `expenses`, `members`, `scheduleVotes`,
/// `photos`) with new list instances when data changes, rather than mutating
/// the existing lists in place.
/// {@endtemplate}

/// The exact identity scope allowed to retain a workspace memo during a
/// refresh. A new viewer, auth generation, or trip starts with no memo.
class WorkspaceMemoRetentionKey {
  const WorkspaceMemoRetentionKey({
    required this.userId,
    required this.generation,
    required this.tripId,
  });

  final String userId;
  final int generation;
  final String tripId;

  @override
  bool operator ==(Object other) =>
      other is WorkspaceMemoRetentionKey &&
      other.userId == userId &&
      other.generation == generation &&
      other.tripId == tripId;

  @override
  int get hashCode => Object.hash(userId, generation, tripId);
}

/// Retains the last workspace memo only across a refresh for the same viewer,
/// auth generation, and trip.
class WorkspaceMemoRetention {
  WorkspaceMemoRetentionKey? _key;
  WorkspaceMemo? _memo;

  WorkspaceMemo? resolve({
    required WorkspaceMemoRetentionKey? key,
    required TripWorkspaceState state,
  }) {
    if (key == null) {
      _key = null;
      _memo = null;
      return null;
    }

    if (_key != key) {
      _key = key;
      _memo = null;
    }

    return state.whenOrNull(
          success: (workspace) => _memo = WorkspaceMemo(workspace),
        ) ??
        _memo;
  }
}

class WorkspaceMemo {
  WorkspaceMemo(this.workspace) {
    _placesById = {for (final place in workspace.places) place.id: place};

    _membersById = {for (final member in workspace.members) member.id: member};

    _expensesBySchedule = <String, List<Expense>>{};
    for (final expense in workspace.expenses) {
      final scheduleId = expense.scheduleId;
      if (scheduleId == null) continue;
      (_expensesBySchedule[scheduleId] ??= []).add(expense);
    }

    _votesBySchedule = <String, List<ScheduleVote>>{};
    for (final vote in workspace.scheduleVotes) {
      (_votesBySchedule[vote.scheduleId] ??= []).add(vote);
    }

    _firstPhotoBySchedule = <String, Photo?>{};
    for (final photo in workspace.photos) {
      final scheduleId = photo.scheduleId;
      if (scheduleId == null) continue;
      _firstPhotoBySchedule.putIfAbsent(scheduleId, () => photo);
    }
  }

  final TripWorkspace workspace;

  late final Map<String, Place> _placesById;
  late final Map<String, TripMember> _membersById;
  late final Map<String, List<Expense>> _expensesBySchedule;
  late final Map<String, List<ScheduleVote>> _votesBySchedule;
  late final Map<String, Photo?> _firstPhotoBySchedule;

  /// Looks up a place by id in O(1).
  Place? placeFor(String? placeId) {
    if (placeId == null) return null;
    return _placesById[placeId];
  }

  /// Returns raw currency -> amount totals for a schedule, excluding deposits.
  Map<String, double> expenseTotals(String scheduleId) {
    final expenses = (_expensesBySchedule[scheduleId] ?? []).where(
      (expense) => !expense.isDeposit,
    );

    final totals = <String, double>{};
    for (final expense in expenses) {
      totals[expense.currency] =
          (totals[expense.currency] ?? 0) + expense.totalAmount;
    }
    return totals;
  }

  /// Returns the distance in kilometres between [p1] and [p2], or null when the
  /// places are missing or too close (under 50m).
  double? travelDistanceKm(Place? p1, Place? p2) {
    if (p1 == null || p2 == null) return null;
    if (p1.lat == 0 && p1.lng == 0) return null;
    if (p2.lat == 0 && p2.lng == 0) return null;

    final dist = _calculateDistance(p1.lat, p1.lng, p2.lat, p2.lng);
    if (dist < 0.05) return null; // 50m 미만은 표시하지 않음
    return dist;
  }

  double _calculateDistance(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const p = 0.017453292519943295; // math.PI / 180
    final a =
        0.5 -
        math.cos((lat2 - lat1) * p) / 2 +
        math.cos(lat1 * p) *
            math.cos(lat2 * p) *
            (1 - math.cos((lng2 - lng1) * p)) /
            2;
    return 12742 * math.asin(math.sqrt(a)); // km 반환
  }

  /// Returns vote information for a wishlist schedule in O(1).
  WishlistVoteInfo wishlistVotes(String scheduleId) {
    final votes = _votesBySchedule[scheduleId] ?? const [];
    var yesCount = 0;
    var noCount = 0;
    final votedMembers = <TripMember>[];
    for (final vote in votes) {
      if (vote.vote) {
        yesCount++;
      } else {
        noCount++;
      }
      final member = _membersById[vote.userId];
      if (member != null) {
        votedMembers.add(member);
      }
    }
    return WishlistVoteInfo(
      votes: votes,
      yesCount: yesCount,
      noCount: noCount,
      votedMembers: votedMembers,
    );
  }

  /// Looks up a member by id in O(1).
  TripMember? memberFor(String? userId) {
    if (userId == null) return null;
    return _membersById[userId];
  }

  /// Returns the member, or a synthetic viewer member if the member is not found.
  TripMember memberOrViewer(String? userId) {
    return memberFor(userId) ??
        TripMember(
          id: userId ?? '',
          name: '사용자',
          role: 'viewer',
          status: 'accepted',
        );
  }

  /// Returns the member name, or [fallback] if the member is not found.
  String memberName(String userId, {String fallback = '알 수 없는 멤버'}) {
    return memberFor(userId)?.name ?? fallback;
  }

  /// Returns the first owner in the workspace, or null if none.
  TripMember? get owner {
    for (final member in workspace.members) {
      if (member.role == 'owner') return member;
    }
    return null;
  }

  /// Whether the given user is the workspace owner.
  bool isOwner(String? userId) {
    final member = memberFor(userId);
    return member != null && member.role == 'owner';
  }

  /// Whether the timeline item can be deleted given the user's role.
  bool canDeleteTimelineItem({
    required bool isViewer,
    required String? currentUserId,
    required String createdBy,
  }) {
    if (isViewer) return false;
    final role = memberFor(currentUserId)?.role;
    return role == 'owner' || (role == 'editor' && createdBy == currentUserId);
  }

  /// Returns the first uploaded photo linked to [scheduleId], or null.
  Photo? firstPhotoForSchedule(String scheduleId) {
    return _firstPhotoBySchedule[scheduleId];
  }
}

/// Vote summary for a wishlist schedule.
class WishlistVoteInfo {
  const WishlistVoteInfo({
    required this.votes,
    required this.yesCount,
    required this.noCount,
    required this.votedMembers,
  });

  final List<ScheduleVote> votes;
  final int yesCount;
  final int noCount;

  /// Members who cast a vote, in vote order. Used for voter avatar stacks.
  final List<TripMember> votedMembers;
}

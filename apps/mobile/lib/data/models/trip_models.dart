import 'package:freezed_annotation/freezed_annotation.dart';

part 'trip_models.freezed.dart';
part 'trip_models.g.dart';

enum ExpenseVisibility { trip, private }

@freezed
abstract class Trip with _$Trip {
  const factory Trip({
    required String id,
    required String title,
    required String startDate,
    required String endDate,
    required String description,
    required String baseCurrency,
    String? gphotosAlbumUrl,
  }) = _Trip;

  factory Trip.fromJson(Map<String, dynamic> json) => _$TripFromJson(json);
}

@freezed
abstract class TripMember with _$TripMember {
  const factory TripMember({
    required String id,
    required String name,
    String? avatarUrl,
    required String role,
    required String status,
    @Default(0) int uploadCount,
  }) = _TripMember;

  factory TripMember.fromJson(Map<String, dynamic> json) =>
      _$TripMemberFromJson(json);
}

@freezed
abstract class Place with _$Place {
  const factory Place({
    required String id,
    required String tripId,
    required String name,
    required String address,
    required double lat,
    required double lng,
    required String category,
    required String memo,
    required String review,
    required bool isWishlist,
  }) = _Place;

  factory Place.fromJson(Map<String, dynamic> json) => _$PlaceFromJson(json);
}

@freezed
abstract class ScheduleItem with _$ScheduleItem {
  const factory ScheduleItem({
    required String id,
    required String tripId,
    String? placeId,
    required String title,
    required String description,
    required String? startAt,
    required String? endAt,
    required num sortOrder,
    required String createdBy,
    required String status,
    String? stopId,
    String? departureStopId,
    String? arrivalStopId,
    String? localStartDate,
    String? localStartTime,
    String? timezone,
    String? localEndDate,
    String? localEndTime,
    String? endTimezone,
  }) = _ScheduleItem;

  factory ScheduleItem.fromJson(Map<String, dynamic> json) =>
      _$ScheduleItemFromJson(json);
}

@freezed
abstract class ScheduleVote with _$ScheduleVote {
  const factory ScheduleVote({
    required String id,
    required String tripId,
    required String scheduleId,
    required String userId,
    required bool vote,
    required String createdAt,
  }) = _ScheduleVote;

  factory ScheduleVote.fromJson(Map<String, dynamic> json) =>
      _$ScheduleVoteFromJson(json);
}

@freezed
abstract class Expense with _$Expense {
  const factory Expense({
    required String id,
    required String tripId,
    String? scheduleId,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required double amountBase,
    required String paidBy,
    required String createdBy,
    required ExpenseVisibility visibility,
    required String splitType,
    required String expenseDate,
    required String note,
    required String payerType,
    required String payMethod,
    required bool isDeposit,
    required List<String> splitMembers,
    String? settlementStatus,
    // 신규 정산 시스템 필드
    @Default('personal') String paymentType,
    @Default([]) List<String> excludedMembers,
    @Default({}) Map<String, double> splits,
    @Default({}) Map<String, bool> settledSplits,
  }) = _Expense;

  factory Expense.fromJson(Map<String, dynamic> json) =>
      _$ExpenseFromJson(json);
}

@freezed
abstract class Photo with _$Photo {
  const factory Photo({
    required String id,
    required String tripId,
    String? scheduleId,
    required String storagePath,
    required String uploadedBy,
    required String uploadedAt,
    required double? lat,
    required double? lng,
    required String? takenAt,
    required String displayUrl,
    required String thumbnailUrl,
  }) = _Photo;

  factory Photo.fromJson(Map<String, dynamic> json) => _$PhotoFromJson(json);
}

@freezed
abstract class TripWorkspace with _$TripWorkspace {
  const factory TripWorkspace({
    required Trip trip,
    required List<TripMember> members,
    required List<Place> places,
    required List<ScheduleItem> schedules,
    required List<Expense> expenses,
    required List<Photo> photos,
    required List<ScheduleVote> scheduleVotes,
    required List<ShoppingItem> shoppingItems,
  }) = _TripWorkspace;

  factory TripWorkspace.fromJson(Map<String, dynamic> json) =>
      _$TripWorkspaceFromJson(json);
}

@freezed
abstract class ShoppingItem with _$ShoppingItem {
  const factory ShoppingItem({
    required String id,
    required String tripId,
    required String name,
    @Default('etc') String category,
    double? targetPrice,
    double? actualPrice,
    // Exact database decimals. Legacy numbers cannot supply missing text.
    String? targetPriceText,
    String? actualPriceText,
    @Default('JPY') String currency,
    String? memo,
    String? imageUrl,
    @Default(false) bool isPurchased,
    required String createdBy,
    required String createdAt,
    required String updatedAt,
  }) = _ShoppingItem;

  factory ShoppingItem.fromJson(Map<String, dynamic> json) =>
      _$ShoppingItemFromJson(json);
}

@freezed
abstract class NotificationItem with _$NotificationItem {
  const factory NotificationItem({
    required String id,
    String? tripId,
    required String userId,
    @Default('general') String type,
    required String title,
    @Default('') String body,
    String? url,
    required String dedupeKey,
    @Default(false) bool isRead,
    required String createdAt,
  }) = _NotificationItem;

  factory NotificationItem.fromJson(Map<String, dynamic> json) =>
      _$NotificationItemFromJson(json);
}

@freezed
abstract class UserProfile with _$UserProfile {
  const factory UserProfile({
    required String id,
    required String email,
    String? name,
    String? avatarUrl,
    required String createdAt,
    @Default('KRW') String baseCurrency,
  }) = _UserProfile;

  factory UserProfile.fromJson(Map<String, dynamic> json) =>
      _$UserProfileFromJson(json);
}

class PlaceRating {
  final String userId;
  final int rating;
  final String name;
  final String avatarUrl;

  const PlaceRating({
    required this.userId,
    required this.rating,
    required this.name,
    required this.avatarUrl,
  });
}

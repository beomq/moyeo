// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'trip_models.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_$TripImpl _$$TripImplFromJson(Map<String, dynamic> json) => _$TripImpl(
  id: json['id'] as String,
  title: json['title'] as String,
  startDate: json['startDate'] as String,
  endDate: json['endDate'] as String,
  description: json['description'] as String,
  baseCurrency: json['baseCurrency'] as String,
  gphotosAlbumUrl: json['gphotosAlbumUrl'] as String?,
);

Map<String, dynamic> _$$TripImplToJson(_$TripImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'startDate': instance.startDate,
      'endDate': instance.endDate,
      'description': instance.description,
      'baseCurrency': instance.baseCurrency,
      'gphotosAlbumUrl': instance.gphotosAlbumUrl,
    };

_$TripMemberImpl _$$TripMemberImplFromJson(Map<String, dynamic> json) =>
    _$TripMemberImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      avatarUrl: json['avatarUrl'] as String?,
      role: json['role'] as String,
      status: json['status'] as String,
      uploadCount: (json['uploadCount'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$$TripMemberImplToJson(_$TripMemberImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'avatarUrl': instance.avatarUrl,
      'role': instance.role,
      'status': instance.status,
      'uploadCount': instance.uploadCount,
    };

_$PlaceImpl _$$PlaceImplFromJson(Map<String, dynamic> json) => _$PlaceImpl(
  id: json['id'] as String,
  tripId: json['tripId'] as String,
  name: json['name'] as String,
  address: json['address'] as String,
  lat: (json['lat'] as num).toDouble(),
  lng: (json['lng'] as num).toDouble(),
  category: json['category'] as String,
  memo: json['memo'] as String,
  review: json['review'] as String,
  isWishlist: json['isWishlist'] as bool,
);

Map<String, dynamic> _$$PlaceImplToJson(_$PlaceImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'tripId': instance.tripId,
      'name': instance.name,
      'address': instance.address,
      'lat': instance.lat,
      'lng': instance.lng,
      'category': instance.category,
      'memo': instance.memo,
      'review': instance.review,
      'isWishlist': instance.isWishlist,
    };

_$ScheduleItemImpl _$$ScheduleItemImplFromJson(Map<String, dynamic> json) =>
    _$ScheduleItemImpl(
      id: json['id'] as String,
      tripId: json['tripId'] as String,
      placeId: json['placeId'] as String?,
      title: json['title'] as String,
      description: json['description'] as String,
      startAt: json['startAt'] as String?,
      endAt: json['endAt'] as String?,
      sortOrder: json['sortOrder'] as num,
      createdBy: json['createdBy'] as String,
      status: json['status'] as String,
      stopId: json['stopId'] as String?,
      departureStopId: json['departureStopId'] as String?,
      arrivalStopId: json['arrivalStopId'] as String?,
      localStartDate: json['localStartDate'] as String?,
      localStartTime: json['localStartTime'] as String?,
      timezone: json['timezone'] as String?,
      localEndDate: json['localEndDate'] as String?,
      localEndTime: json['localEndTime'] as String?,
      endTimezone: json['endTimezone'] as String?,
    );

Map<String, dynamic> _$$ScheduleItemImplToJson(_$ScheduleItemImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'tripId': instance.tripId,
      'placeId': instance.placeId,
      'title': instance.title,
      'description': instance.description,
      'startAt': instance.startAt,
      'endAt': instance.endAt,
      'sortOrder': instance.sortOrder,
      'createdBy': instance.createdBy,
      'status': instance.status,
      'stopId': instance.stopId,
      'departureStopId': instance.departureStopId,
      'arrivalStopId': instance.arrivalStopId,
      'localStartDate': instance.localStartDate,
      'localStartTime': instance.localStartTime,
      'timezone': instance.timezone,
      'localEndDate': instance.localEndDate,
      'localEndTime': instance.localEndTime,
      'endTimezone': instance.endTimezone,
    };

_$ScheduleVoteImpl _$$ScheduleVoteImplFromJson(Map<String, dynamic> json) =>
    _$ScheduleVoteImpl(
      id: json['id'] as String,
      tripId: json['tripId'] as String,
      scheduleId: json['scheduleId'] as String,
      userId: json['userId'] as String,
      vote: json['vote'] as bool,
      createdAt: json['createdAt'] as String,
    );

Map<String, dynamic> _$$ScheduleVoteImplToJson(_$ScheduleVoteImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'tripId': instance.tripId,
      'scheduleId': instance.scheduleId,
      'userId': instance.userId,
      'vote': instance.vote,
      'createdAt': instance.createdAt,
    };

_$ExpenseImpl _$$ExpenseImplFromJson(Map<String, dynamic> json) =>
    _$ExpenseImpl(
      id: json['id'] as String,
      tripId: json['tripId'] as String,
      scheduleId: json['scheduleId'] as String?,
      title: json['title'] as String,
      totalAmount: (json['totalAmount'] as num).toDouble(),
      currency: json['currency'] as String,
      fxRate: (json['fxRate'] as num).toDouble(),
      amountBase: (json['amountBase'] as num).toDouble(),
      paidBy: json['paidBy'] as String,
      createdBy: json['createdBy'] as String,
      visibility: $enumDecode(_$ExpenseVisibilityEnumMap, json['visibility']),
      splitType: json['splitType'] as String,
      expenseDate: json['expenseDate'] as String,
      note: json['note'] as String,
      payerType: json['payerType'] as String,
      payMethod: json['payMethod'] as String,
      isDeposit: json['isDeposit'] as bool,
      splitMembers:
          (json['splitMembers'] as List<dynamic>)
              .map((e) => e as String)
              .toList(),
      settlementStatus: json['settlementStatus'] as String?,
      paymentType: json['paymentType'] as String? ?? 'personal',
      excludedMembers:
          (json['excludedMembers'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      splits:
          (json['splits'] as Map<String, dynamic>?)?.map(
            (k, e) => MapEntry(k, (e as num).toDouble()),
          ) ??
          const {},
      settledSplits:
          (json['settledSplits'] as Map<String, dynamic>?)?.map(
            (k, e) => MapEntry(k, e as bool),
          ) ??
          const {},
    );

Map<String, dynamic> _$$ExpenseImplToJson(_$ExpenseImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'tripId': instance.tripId,
      'scheduleId': instance.scheduleId,
      'title': instance.title,
      'totalAmount': instance.totalAmount,
      'currency': instance.currency,
      'fxRate': instance.fxRate,
      'amountBase': instance.amountBase,
      'paidBy': instance.paidBy,
      'createdBy': instance.createdBy,
      'visibility': _$ExpenseVisibilityEnumMap[instance.visibility]!,
      'splitType': instance.splitType,
      'expenseDate': instance.expenseDate,
      'note': instance.note,
      'payerType': instance.payerType,
      'payMethod': instance.payMethod,
      'isDeposit': instance.isDeposit,
      'splitMembers': instance.splitMembers,
      'settlementStatus': instance.settlementStatus,
      'paymentType': instance.paymentType,
      'excludedMembers': instance.excludedMembers,
      'splits': instance.splits,
      'settledSplits': instance.settledSplits,
    };

const _$ExpenseVisibilityEnumMap = {
  ExpenseVisibility.trip: 'trip',
  ExpenseVisibility.private: 'private',
};

_$PhotoImpl _$$PhotoImplFromJson(Map<String, dynamic> json) => _$PhotoImpl(
  id: json['id'] as String,
  tripId: json['tripId'] as String,
  scheduleId: json['scheduleId'] as String?,
  storagePath: json['storagePath'] as String,
  uploadedBy: json['uploadedBy'] as String,
  uploadedAt: json['uploadedAt'] as String,
  lat: (json['lat'] as num?)?.toDouble(),
  lng: (json['lng'] as num?)?.toDouble(),
  takenAt: json['takenAt'] as String?,
  displayUrl: json['displayUrl'] as String,
  thumbnailUrl: json['thumbnailUrl'] as String,
);

Map<String, dynamic> _$$PhotoImplToJson(_$PhotoImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'tripId': instance.tripId,
      'scheduleId': instance.scheduleId,
      'storagePath': instance.storagePath,
      'uploadedBy': instance.uploadedBy,
      'uploadedAt': instance.uploadedAt,
      'lat': instance.lat,
      'lng': instance.lng,
      'takenAt': instance.takenAt,
      'displayUrl': instance.displayUrl,
      'thumbnailUrl': instance.thumbnailUrl,
    };

_$TripWorkspaceImpl _$$TripWorkspaceImplFromJson(Map<String, dynamic> json) =>
    _$TripWorkspaceImpl(
      trip: Trip.fromJson(json['trip'] as Map<String, dynamic>),
      members:
          (json['members'] as List<dynamic>)
              .map((e) => TripMember.fromJson(e as Map<String, dynamic>))
              .toList(),
      places:
          (json['places'] as List<dynamic>)
              .map((e) => Place.fromJson(e as Map<String, dynamic>))
              .toList(),
      schedules:
          (json['schedules'] as List<dynamic>)
              .map((e) => ScheduleItem.fromJson(e as Map<String, dynamic>))
              .toList(),
      expenses:
          (json['expenses'] as List<dynamic>)
              .map((e) => Expense.fromJson(e as Map<String, dynamic>))
              .toList(),
      photos:
          (json['photos'] as List<dynamic>)
              .map((e) => Photo.fromJson(e as Map<String, dynamic>))
              .toList(),
      scheduleVotes:
          (json['scheduleVotes'] as List<dynamic>)
              .map((e) => ScheduleVote.fromJson(e as Map<String, dynamic>))
              .toList(),
      shoppingItems:
          (json['shoppingItems'] as List<dynamic>)
              .map((e) => ShoppingItem.fromJson(e as Map<String, dynamic>))
              .toList(),
    );

Map<String, dynamic> _$$TripWorkspaceImplToJson(_$TripWorkspaceImpl instance) =>
    <String, dynamic>{
      'trip': instance.trip,
      'members': instance.members,
      'places': instance.places,
      'schedules': instance.schedules,
      'expenses': instance.expenses,
      'photos': instance.photos,
      'scheduleVotes': instance.scheduleVotes,
      'shoppingItems': instance.shoppingItems,
    };

_$ShoppingItemImpl _$$ShoppingItemImplFromJson(Map<String, dynamic> json) =>
    _$ShoppingItemImpl(
      id: json['id'] as String,
      tripId: json['tripId'] as String,
      name: json['name'] as String,
      category: json['category'] as String? ?? 'etc',
      targetPrice: (json['targetPrice'] as num?)?.toDouble(),
      actualPrice: (json['actualPrice'] as num?)?.toDouble(),
      targetPriceText: json['targetPriceText'] as String?,
      actualPriceText: json['actualPriceText'] as String?,
      currency: json['currency'] as String? ?? 'JPY',
      memo: json['memo'] as String?,
      imageUrl: json['imageUrl'] as String?,
      isPurchased: json['isPurchased'] as bool? ?? false,
      createdBy: json['createdBy'] as String,
      createdAt: json['createdAt'] as String,
      updatedAt: json['updatedAt'] as String,
    );

Map<String, dynamic> _$$ShoppingItemImplToJson(_$ShoppingItemImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'tripId': instance.tripId,
      'name': instance.name,
      'category': instance.category,
      'targetPrice': instance.targetPrice,
      'actualPrice': instance.actualPrice,
      'targetPriceText': instance.targetPriceText,
      'actualPriceText': instance.actualPriceText,
      'currency': instance.currency,
      'memo': instance.memo,
      'imageUrl': instance.imageUrl,
      'isPurchased': instance.isPurchased,
      'createdBy': instance.createdBy,
      'createdAt': instance.createdAt,
      'updatedAt': instance.updatedAt,
    };

_$NotificationItemImpl _$$NotificationItemImplFromJson(
  Map<String, dynamic> json,
) => _$NotificationItemImpl(
  id: json['id'] as String,
  tripId: json['tripId'] as String?,
  userId: json['userId'] as String,
  type: json['type'] as String? ?? 'general',
  title: json['title'] as String,
  body: json['body'] as String? ?? '',
  url: json['url'] as String?,
  dedupeKey: json['dedupeKey'] as String,
  isRead: json['isRead'] as bool? ?? false,
  createdAt: json['createdAt'] as String,
);

Map<String, dynamic> _$$NotificationItemImplToJson(
  _$NotificationItemImpl instance,
) => <String, dynamic>{
  'id': instance.id,
  'tripId': instance.tripId,
  'userId': instance.userId,
  'type': instance.type,
  'title': instance.title,
  'body': instance.body,
  'url': instance.url,
  'dedupeKey': instance.dedupeKey,
  'isRead': instance.isRead,
  'createdAt': instance.createdAt,
};

_$UserProfileImpl _$$UserProfileImplFromJson(Map<String, dynamic> json) =>
    _$UserProfileImpl(
      id: json['id'] as String,
      email: json['email'] as String,
      name: json['name'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      createdAt: json['createdAt'] as String,
      baseCurrency: json['baseCurrency'] as String? ?? 'KRW',
    );

Map<String, dynamic> _$$UserProfileImplToJson(_$UserProfileImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'email': instance.email,
      'name': instance.name,
      'avatarUrl': instance.avatarUrl,
      'createdAt': instance.createdAt,
      'baseCurrency': instance.baseCurrency,
    };

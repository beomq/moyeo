// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'trip_models.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

T _$identity<T>(T value) => value;

final _privateConstructorUsedError = UnsupportedError(
  'It seems like you constructed your class using `MyClass._()`. This constructor is only meant to be used by freezed and you are not supposed to need it nor use it.\nPlease check the documentation here for more information: https://github.com/rrousselGit/freezed#adding-getters-and-methods-to-our-models',
);

Trip _$TripFromJson(Map<String, dynamic> json) {
  return _Trip.fromJson(json);
}

/// @nodoc
mixin _$Trip {
  String get id => throw _privateConstructorUsedError;
  String get title => throw _privateConstructorUsedError;
  String get startDate => throw _privateConstructorUsedError;
  String get endDate => throw _privateConstructorUsedError;
  String get description => throw _privateConstructorUsedError;
  String get baseCurrency => throw _privateConstructorUsedError;
  String? get gphotosAlbumUrl => throw _privateConstructorUsedError;

  /// Serializes this Trip to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of Trip
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $TripCopyWith<Trip> get copyWith => throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $TripCopyWith<$Res> {
  factory $TripCopyWith(Trip value, $Res Function(Trip) then) =
      _$TripCopyWithImpl<$Res, Trip>;
  @useResult
  $Res call({
    String id,
    String title,
    String startDate,
    String endDate,
    String description,
    String baseCurrency,
    String? gphotosAlbumUrl,
  });
}

/// @nodoc
class _$TripCopyWithImpl<$Res, $Val extends Trip>
    implements $TripCopyWith<$Res> {
  _$TripCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of Trip
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? title = null,
    Object? startDate = null,
    Object? endDate = null,
    Object? description = null,
    Object? baseCurrency = null,
    Object? gphotosAlbumUrl = freezed,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            title:
                null == title
                    ? _value.title
                    : title // ignore: cast_nullable_to_non_nullable
                        as String,
            startDate:
                null == startDate
                    ? _value.startDate
                    : startDate // ignore: cast_nullable_to_non_nullable
                        as String,
            endDate:
                null == endDate
                    ? _value.endDate
                    : endDate // ignore: cast_nullable_to_non_nullable
                        as String,
            description:
                null == description
                    ? _value.description
                    : description // ignore: cast_nullable_to_non_nullable
                        as String,
            baseCurrency:
                null == baseCurrency
                    ? _value.baseCurrency
                    : baseCurrency // ignore: cast_nullable_to_non_nullable
                        as String,
            gphotosAlbumUrl:
                freezed == gphotosAlbumUrl
                    ? _value.gphotosAlbumUrl
                    : gphotosAlbumUrl // ignore: cast_nullable_to_non_nullable
                        as String?,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$TripImplCopyWith<$Res> implements $TripCopyWith<$Res> {
  factory _$$TripImplCopyWith(
    _$TripImpl value,
    $Res Function(_$TripImpl) then,
  ) = __$$TripImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String title,
    String startDate,
    String endDate,
    String description,
    String baseCurrency,
    String? gphotosAlbumUrl,
  });
}

/// @nodoc
class __$$TripImplCopyWithImpl<$Res>
    extends _$TripCopyWithImpl<$Res, _$TripImpl>
    implements _$$TripImplCopyWith<$Res> {
  __$$TripImplCopyWithImpl(_$TripImpl _value, $Res Function(_$TripImpl) _then)
    : super(_value, _then);

  /// Create a copy of Trip
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? title = null,
    Object? startDate = null,
    Object? endDate = null,
    Object? description = null,
    Object? baseCurrency = null,
    Object? gphotosAlbumUrl = freezed,
  }) {
    return _then(
      _$TripImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        title:
            null == title
                ? _value.title
                : title // ignore: cast_nullable_to_non_nullable
                    as String,
        startDate:
            null == startDate
                ? _value.startDate
                : startDate // ignore: cast_nullable_to_non_nullable
                    as String,
        endDate:
            null == endDate
                ? _value.endDate
                : endDate // ignore: cast_nullable_to_non_nullable
                    as String,
        description:
            null == description
                ? _value.description
                : description // ignore: cast_nullable_to_non_nullable
                    as String,
        baseCurrency:
            null == baseCurrency
                ? _value.baseCurrency
                : baseCurrency // ignore: cast_nullable_to_non_nullable
                    as String,
        gphotosAlbumUrl:
            freezed == gphotosAlbumUrl
                ? _value.gphotosAlbumUrl
                : gphotosAlbumUrl // ignore: cast_nullable_to_non_nullable
                    as String?,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$TripImpl implements _Trip {
  const _$TripImpl({
    required this.id,
    required this.title,
    required this.startDate,
    required this.endDate,
    required this.description,
    required this.baseCurrency,
    this.gphotosAlbumUrl,
  });

  factory _$TripImpl.fromJson(Map<String, dynamic> json) =>
      _$$TripImplFromJson(json);

  @override
  final String id;
  @override
  final String title;
  @override
  final String startDate;
  @override
  final String endDate;
  @override
  final String description;
  @override
  final String baseCurrency;
  @override
  final String? gphotosAlbumUrl;

  @override
  String toString() {
    return 'Trip(id: $id, title: $title, startDate: $startDate, endDate: $endDate, description: $description, baseCurrency: $baseCurrency, gphotosAlbumUrl: $gphotosAlbumUrl)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$TripImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.title, title) || other.title == title) &&
            (identical(other.startDate, startDate) ||
                other.startDate == startDate) &&
            (identical(other.endDate, endDate) || other.endDate == endDate) &&
            (identical(other.description, description) ||
                other.description == description) &&
            (identical(other.baseCurrency, baseCurrency) ||
                other.baseCurrency == baseCurrency) &&
            (identical(other.gphotosAlbumUrl, gphotosAlbumUrl) ||
                other.gphotosAlbumUrl == gphotosAlbumUrl));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(
    runtimeType,
    id,
    title,
    startDate,
    endDate,
    description,
    baseCurrency,
    gphotosAlbumUrl,
  );

  /// Create a copy of Trip
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$TripImplCopyWith<_$TripImpl> get copyWith =>
      __$$TripImplCopyWithImpl<_$TripImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$TripImplToJson(this);
  }
}

abstract class _Trip implements Trip {
  const factory _Trip({
    required final String id,
    required final String title,
    required final String startDate,
    required final String endDate,
    required final String description,
    required final String baseCurrency,
    final String? gphotosAlbumUrl,
  }) = _$TripImpl;

  factory _Trip.fromJson(Map<String, dynamic> json) = _$TripImpl.fromJson;

  @override
  String get id;
  @override
  String get title;
  @override
  String get startDate;
  @override
  String get endDate;
  @override
  String get description;
  @override
  String get baseCurrency;
  @override
  String? get gphotosAlbumUrl;

  /// Create a copy of Trip
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$TripImplCopyWith<_$TripImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

TripMember _$TripMemberFromJson(Map<String, dynamic> json) {
  return _TripMember.fromJson(json);
}

/// @nodoc
mixin _$TripMember {
  String get id => throw _privateConstructorUsedError;
  String get name => throw _privateConstructorUsedError;
  String? get avatarUrl => throw _privateConstructorUsedError;
  String get role => throw _privateConstructorUsedError;
  String get status => throw _privateConstructorUsedError;
  int get uploadCount => throw _privateConstructorUsedError;

  /// Serializes this TripMember to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of TripMember
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $TripMemberCopyWith<TripMember> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $TripMemberCopyWith<$Res> {
  factory $TripMemberCopyWith(
    TripMember value,
    $Res Function(TripMember) then,
  ) = _$TripMemberCopyWithImpl<$Res, TripMember>;
  @useResult
  $Res call({
    String id,
    String name,
    String? avatarUrl,
    String role,
    String status,
    int uploadCount,
  });
}

/// @nodoc
class _$TripMemberCopyWithImpl<$Res, $Val extends TripMember>
    implements $TripMemberCopyWith<$Res> {
  _$TripMemberCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of TripMember
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? name = null,
    Object? avatarUrl = freezed,
    Object? role = null,
    Object? status = null,
    Object? uploadCount = null,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            name:
                null == name
                    ? _value.name
                    : name // ignore: cast_nullable_to_non_nullable
                        as String,
            avatarUrl:
                freezed == avatarUrl
                    ? _value.avatarUrl
                    : avatarUrl // ignore: cast_nullable_to_non_nullable
                        as String?,
            role:
                null == role
                    ? _value.role
                    : role // ignore: cast_nullable_to_non_nullable
                        as String,
            status:
                null == status
                    ? _value.status
                    : status // ignore: cast_nullable_to_non_nullable
                        as String,
            uploadCount:
                null == uploadCount
                    ? _value.uploadCount
                    : uploadCount // ignore: cast_nullable_to_non_nullable
                        as int,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$TripMemberImplCopyWith<$Res>
    implements $TripMemberCopyWith<$Res> {
  factory _$$TripMemberImplCopyWith(
    _$TripMemberImpl value,
    $Res Function(_$TripMemberImpl) then,
  ) = __$$TripMemberImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String name,
    String? avatarUrl,
    String role,
    String status,
    int uploadCount,
  });
}

/// @nodoc
class __$$TripMemberImplCopyWithImpl<$Res>
    extends _$TripMemberCopyWithImpl<$Res, _$TripMemberImpl>
    implements _$$TripMemberImplCopyWith<$Res> {
  __$$TripMemberImplCopyWithImpl(
    _$TripMemberImpl _value,
    $Res Function(_$TripMemberImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of TripMember
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? name = null,
    Object? avatarUrl = freezed,
    Object? role = null,
    Object? status = null,
    Object? uploadCount = null,
  }) {
    return _then(
      _$TripMemberImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        name:
            null == name
                ? _value.name
                : name // ignore: cast_nullable_to_non_nullable
                    as String,
        avatarUrl:
            freezed == avatarUrl
                ? _value.avatarUrl
                : avatarUrl // ignore: cast_nullable_to_non_nullable
                    as String?,
        role:
            null == role
                ? _value.role
                : role // ignore: cast_nullable_to_non_nullable
                    as String,
        status:
            null == status
                ? _value.status
                : status // ignore: cast_nullable_to_non_nullable
                    as String,
        uploadCount:
            null == uploadCount
                ? _value.uploadCount
                : uploadCount // ignore: cast_nullable_to_non_nullable
                    as int,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$TripMemberImpl implements _TripMember {
  const _$TripMemberImpl({
    required this.id,
    required this.name,
    this.avatarUrl,
    required this.role,
    required this.status,
    this.uploadCount = 0,
  });

  factory _$TripMemberImpl.fromJson(Map<String, dynamic> json) =>
      _$$TripMemberImplFromJson(json);

  @override
  final String id;
  @override
  final String name;
  @override
  final String? avatarUrl;
  @override
  final String role;
  @override
  final String status;
  @override
  @JsonKey()
  final int uploadCount;

  @override
  String toString() {
    return 'TripMember(id: $id, name: $name, avatarUrl: $avatarUrl, role: $role, status: $status, uploadCount: $uploadCount)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$TripMemberImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.avatarUrl, avatarUrl) ||
                other.avatarUrl == avatarUrl) &&
            (identical(other.role, role) || other.role == role) &&
            (identical(other.status, status) || other.status == status) &&
            (identical(other.uploadCount, uploadCount) ||
                other.uploadCount == uploadCount));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, id, name, avatarUrl, role, status, uploadCount);

  /// Create a copy of TripMember
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$TripMemberImplCopyWith<_$TripMemberImpl> get copyWith =>
      __$$TripMemberImplCopyWithImpl<_$TripMemberImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$TripMemberImplToJson(this);
  }
}

abstract class _TripMember implements TripMember {
  const factory _TripMember({
    required final String id,
    required final String name,
    final String? avatarUrl,
    required final String role,
    required final String status,
    final int uploadCount,
  }) = _$TripMemberImpl;

  factory _TripMember.fromJson(Map<String, dynamic> json) =
      _$TripMemberImpl.fromJson;

  @override
  String get id;
  @override
  String get name;
  @override
  String? get avatarUrl;
  @override
  String get role;
  @override
  String get status;
  @override
  int get uploadCount;

  /// Create a copy of TripMember
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$TripMemberImplCopyWith<_$TripMemberImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

Place _$PlaceFromJson(Map<String, dynamic> json) {
  return _Place.fromJson(json);
}

/// @nodoc
mixin _$Place {
  String get id => throw _privateConstructorUsedError;
  String get tripId => throw _privateConstructorUsedError;
  String get name => throw _privateConstructorUsedError;
  String get address => throw _privateConstructorUsedError;
  double get lat => throw _privateConstructorUsedError;
  double get lng => throw _privateConstructorUsedError;
  String get category => throw _privateConstructorUsedError;
  String get memo => throw _privateConstructorUsedError;
  String get review => throw _privateConstructorUsedError;
  bool get isWishlist => throw _privateConstructorUsedError;

  /// Serializes this Place to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of Place
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $PlaceCopyWith<Place> get copyWith => throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $PlaceCopyWith<$Res> {
  factory $PlaceCopyWith(Place value, $Res Function(Place) then) =
      _$PlaceCopyWithImpl<$Res, Place>;
  @useResult
  $Res call({
    String id,
    String tripId,
    String name,
    String address,
    double lat,
    double lng,
    String category,
    String memo,
    String review,
    bool isWishlist,
  });
}

/// @nodoc
class _$PlaceCopyWithImpl<$Res, $Val extends Place>
    implements $PlaceCopyWith<$Res> {
  _$PlaceCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of Place
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? name = null,
    Object? address = null,
    Object? lat = null,
    Object? lng = null,
    Object? category = null,
    Object? memo = null,
    Object? review = null,
    Object? isWishlist = null,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            tripId:
                null == tripId
                    ? _value.tripId
                    : tripId // ignore: cast_nullable_to_non_nullable
                        as String,
            name:
                null == name
                    ? _value.name
                    : name // ignore: cast_nullable_to_non_nullable
                        as String,
            address:
                null == address
                    ? _value.address
                    : address // ignore: cast_nullable_to_non_nullable
                        as String,
            lat:
                null == lat
                    ? _value.lat
                    : lat // ignore: cast_nullable_to_non_nullable
                        as double,
            lng:
                null == lng
                    ? _value.lng
                    : lng // ignore: cast_nullable_to_non_nullable
                        as double,
            category:
                null == category
                    ? _value.category
                    : category // ignore: cast_nullable_to_non_nullable
                        as String,
            memo:
                null == memo
                    ? _value.memo
                    : memo // ignore: cast_nullable_to_non_nullable
                        as String,
            review:
                null == review
                    ? _value.review
                    : review // ignore: cast_nullable_to_non_nullable
                        as String,
            isWishlist:
                null == isWishlist
                    ? _value.isWishlist
                    : isWishlist // ignore: cast_nullable_to_non_nullable
                        as bool,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$PlaceImplCopyWith<$Res> implements $PlaceCopyWith<$Res> {
  factory _$$PlaceImplCopyWith(
    _$PlaceImpl value,
    $Res Function(_$PlaceImpl) then,
  ) = __$$PlaceImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String tripId,
    String name,
    String address,
    double lat,
    double lng,
    String category,
    String memo,
    String review,
    bool isWishlist,
  });
}

/// @nodoc
class __$$PlaceImplCopyWithImpl<$Res>
    extends _$PlaceCopyWithImpl<$Res, _$PlaceImpl>
    implements _$$PlaceImplCopyWith<$Res> {
  __$$PlaceImplCopyWithImpl(
    _$PlaceImpl _value,
    $Res Function(_$PlaceImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of Place
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? name = null,
    Object? address = null,
    Object? lat = null,
    Object? lng = null,
    Object? category = null,
    Object? memo = null,
    Object? review = null,
    Object? isWishlist = null,
  }) {
    return _then(
      _$PlaceImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        tripId:
            null == tripId
                ? _value.tripId
                : tripId // ignore: cast_nullable_to_non_nullable
                    as String,
        name:
            null == name
                ? _value.name
                : name // ignore: cast_nullable_to_non_nullable
                    as String,
        address:
            null == address
                ? _value.address
                : address // ignore: cast_nullable_to_non_nullable
                    as String,
        lat:
            null == lat
                ? _value.lat
                : lat // ignore: cast_nullable_to_non_nullable
                    as double,
        lng:
            null == lng
                ? _value.lng
                : lng // ignore: cast_nullable_to_non_nullable
                    as double,
        category:
            null == category
                ? _value.category
                : category // ignore: cast_nullable_to_non_nullable
                    as String,
        memo:
            null == memo
                ? _value.memo
                : memo // ignore: cast_nullable_to_non_nullable
                    as String,
        review:
            null == review
                ? _value.review
                : review // ignore: cast_nullable_to_non_nullable
                    as String,
        isWishlist:
            null == isWishlist
                ? _value.isWishlist
                : isWishlist // ignore: cast_nullable_to_non_nullable
                    as bool,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$PlaceImpl implements _Place {
  const _$PlaceImpl({
    required this.id,
    required this.tripId,
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
    required this.category,
    required this.memo,
    required this.review,
    required this.isWishlist,
  });

  factory _$PlaceImpl.fromJson(Map<String, dynamic> json) =>
      _$$PlaceImplFromJson(json);

  @override
  final String id;
  @override
  final String tripId;
  @override
  final String name;
  @override
  final String address;
  @override
  final double lat;
  @override
  final double lng;
  @override
  final String category;
  @override
  final String memo;
  @override
  final String review;
  @override
  final bool isWishlist;

  @override
  String toString() {
    return 'Place(id: $id, tripId: $tripId, name: $name, address: $address, lat: $lat, lng: $lng, category: $category, memo: $memo, review: $review, isWishlist: $isWishlist)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$PlaceImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.address, address) || other.address == address) &&
            (identical(other.lat, lat) || other.lat == lat) &&
            (identical(other.lng, lng) || other.lng == lng) &&
            (identical(other.category, category) ||
                other.category == category) &&
            (identical(other.memo, memo) || other.memo == memo) &&
            (identical(other.review, review) || other.review == review) &&
            (identical(other.isWishlist, isWishlist) ||
                other.isWishlist == isWishlist));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(
    runtimeType,
    id,
    tripId,
    name,
    address,
    lat,
    lng,
    category,
    memo,
    review,
    isWishlist,
  );

  /// Create a copy of Place
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$PlaceImplCopyWith<_$PlaceImpl> get copyWith =>
      __$$PlaceImplCopyWithImpl<_$PlaceImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$PlaceImplToJson(this);
  }
}

abstract class _Place implements Place {
  const factory _Place({
    required final String id,
    required final String tripId,
    required final String name,
    required final String address,
    required final double lat,
    required final double lng,
    required final String category,
    required final String memo,
    required final String review,
    required final bool isWishlist,
  }) = _$PlaceImpl;

  factory _Place.fromJson(Map<String, dynamic> json) = _$PlaceImpl.fromJson;

  @override
  String get id;
  @override
  String get tripId;
  @override
  String get name;
  @override
  String get address;
  @override
  double get lat;
  @override
  double get lng;
  @override
  String get category;
  @override
  String get memo;
  @override
  String get review;
  @override
  bool get isWishlist;

  /// Create a copy of Place
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$PlaceImplCopyWith<_$PlaceImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

ScheduleItem _$ScheduleItemFromJson(Map<String, dynamic> json) {
  return _ScheduleItem.fromJson(json);
}

/// @nodoc
mixin _$ScheduleItem {
  String get id => throw _privateConstructorUsedError;
  String get tripId => throw _privateConstructorUsedError;
  String? get placeId => throw _privateConstructorUsedError;
  String get title => throw _privateConstructorUsedError;
  String get description => throw _privateConstructorUsedError;
  String? get startAt => throw _privateConstructorUsedError;
  String? get endAt => throw _privateConstructorUsedError;
  num get sortOrder => throw _privateConstructorUsedError;
  String get createdBy => throw _privateConstructorUsedError;
  String get status => throw _privateConstructorUsedError;
  String? get stopId => throw _privateConstructorUsedError;
  String? get departureStopId => throw _privateConstructorUsedError;
  String? get arrivalStopId => throw _privateConstructorUsedError;
  String? get localStartDate => throw _privateConstructorUsedError;
  String? get localStartTime => throw _privateConstructorUsedError;
  String? get timezone => throw _privateConstructorUsedError;
  String? get localEndDate => throw _privateConstructorUsedError;
  String? get localEndTime => throw _privateConstructorUsedError;
  String? get endTimezone => throw _privateConstructorUsedError;

  /// Serializes this ScheduleItem to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $ScheduleItemCopyWith<ScheduleItem> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $ScheduleItemCopyWith<$Res> {
  factory $ScheduleItemCopyWith(
    ScheduleItem value,
    $Res Function(ScheduleItem) then,
  ) = _$ScheduleItemCopyWithImpl<$Res, ScheduleItem>;
  @useResult
  $Res call({
    String id,
    String tripId,
    String? placeId,
    String title,
    String description,
    String? startAt,
    String? endAt,
    num sortOrder,
    String createdBy,
    String status,
    String? stopId,
    String? departureStopId,
    String? arrivalStopId,
    String? localStartDate,
    String? localStartTime,
    String? timezone,
    String? localEndDate,
    String? localEndTime,
    String? endTimezone,
  });
}

/// @nodoc
class _$ScheduleItemCopyWithImpl<$Res, $Val extends ScheduleItem>
    implements $ScheduleItemCopyWith<$Res> {
  _$ScheduleItemCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? placeId = freezed,
    Object? title = null,
    Object? description = null,
    Object? startAt = freezed,
    Object? endAt = freezed,
    Object? sortOrder = null,
    Object? createdBy = null,
    Object? status = null,
    Object? stopId = freezed,
    Object? departureStopId = freezed,
    Object? arrivalStopId = freezed,
    Object? localStartDate = freezed,
    Object? localStartTime = freezed,
    Object? timezone = freezed,
    Object? localEndDate = freezed,
    Object? localEndTime = freezed,
    Object? endTimezone = freezed,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            tripId:
                null == tripId
                    ? _value.tripId
                    : tripId // ignore: cast_nullable_to_non_nullable
                        as String,
            placeId:
                freezed == placeId
                    ? _value.placeId
                    : placeId // ignore: cast_nullable_to_non_nullable
                        as String?,
            title:
                null == title
                    ? _value.title
                    : title // ignore: cast_nullable_to_non_nullable
                        as String,
            description:
                null == description
                    ? _value.description
                    : description // ignore: cast_nullable_to_non_nullable
                        as String,
            startAt:
                freezed == startAt
                    ? _value.startAt
                    : startAt // ignore: cast_nullable_to_non_nullable
                        as String?,
            endAt:
                freezed == endAt
                    ? _value.endAt
                    : endAt // ignore: cast_nullable_to_non_nullable
                        as String?,
            sortOrder:
                null == sortOrder
                    ? _value.sortOrder
                    : sortOrder // ignore: cast_nullable_to_non_nullable
                        as num,
            createdBy:
                null == createdBy
                    ? _value.createdBy
                    : createdBy // ignore: cast_nullable_to_non_nullable
                        as String,
            status:
                null == status
                    ? _value.status
                    : status // ignore: cast_nullable_to_non_nullable
                        as String,
            stopId:
                freezed == stopId
                    ? _value.stopId
                    : stopId // ignore: cast_nullable_to_non_nullable
                        as String?,
            departureStopId:
                freezed == departureStopId
                    ? _value.departureStopId
                    : departureStopId // ignore: cast_nullable_to_non_nullable
                        as String?,
            arrivalStopId:
                freezed == arrivalStopId
                    ? _value.arrivalStopId
                    : arrivalStopId // ignore: cast_nullable_to_non_nullable
                        as String?,
            localStartDate:
                freezed == localStartDate
                    ? _value.localStartDate
                    : localStartDate // ignore: cast_nullable_to_non_nullable
                        as String?,
            localStartTime:
                freezed == localStartTime
                    ? _value.localStartTime
                    : localStartTime // ignore: cast_nullable_to_non_nullable
                        as String?,
            timezone:
                freezed == timezone
                    ? _value.timezone
                    : timezone // ignore: cast_nullable_to_non_nullable
                        as String?,
            localEndDate:
                freezed == localEndDate
                    ? _value.localEndDate
                    : localEndDate // ignore: cast_nullable_to_non_nullable
                        as String?,
            localEndTime:
                freezed == localEndTime
                    ? _value.localEndTime
                    : localEndTime // ignore: cast_nullable_to_non_nullable
                        as String?,
            endTimezone:
                freezed == endTimezone
                    ? _value.endTimezone
                    : endTimezone // ignore: cast_nullable_to_non_nullable
                        as String?,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$ScheduleItemImplCopyWith<$Res>
    implements $ScheduleItemCopyWith<$Res> {
  factory _$$ScheduleItemImplCopyWith(
    _$ScheduleItemImpl value,
    $Res Function(_$ScheduleItemImpl) then,
  ) = __$$ScheduleItemImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String tripId,
    String? placeId,
    String title,
    String description,
    String? startAt,
    String? endAt,
    num sortOrder,
    String createdBy,
    String status,
    String? stopId,
    String? departureStopId,
    String? arrivalStopId,
    String? localStartDate,
    String? localStartTime,
    String? timezone,
    String? localEndDate,
    String? localEndTime,
    String? endTimezone,
  });
}

/// @nodoc
class __$$ScheduleItemImplCopyWithImpl<$Res>
    extends _$ScheduleItemCopyWithImpl<$Res, _$ScheduleItemImpl>
    implements _$$ScheduleItemImplCopyWith<$Res> {
  __$$ScheduleItemImplCopyWithImpl(
    _$ScheduleItemImpl _value,
    $Res Function(_$ScheduleItemImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? placeId = freezed,
    Object? title = null,
    Object? description = null,
    Object? startAt = freezed,
    Object? endAt = freezed,
    Object? sortOrder = null,
    Object? createdBy = null,
    Object? status = null,
    Object? stopId = freezed,
    Object? departureStopId = freezed,
    Object? arrivalStopId = freezed,
    Object? localStartDate = freezed,
    Object? localStartTime = freezed,
    Object? timezone = freezed,
    Object? localEndDate = freezed,
    Object? localEndTime = freezed,
    Object? endTimezone = freezed,
  }) {
    return _then(
      _$ScheduleItemImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        tripId:
            null == tripId
                ? _value.tripId
                : tripId // ignore: cast_nullable_to_non_nullable
                    as String,
        placeId:
            freezed == placeId
                ? _value.placeId
                : placeId // ignore: cast_nullable_to_non_nullable
                    as String?,
        title:
            null == title
                ? _value.title
                : title // ignore: cast_nullable_to_non_nullable
                    as String,
        description:
            null == description
                ? _value.description
                : description // ignore: cast_nullable_to_non_nullable
                    as String,
        startAt:
            freezed == startAt
                ? _value.startAt
                : startAt // ignore: cast_nullable_to_non_nullable
                    as String?,
        endAt:
            freezed == endAt
                ? _value.endAt
                : endAt // ignore: cast_nullable_to_non_nullable
                    as String?,
        sortOrder:
            null == sortOrder
                ? _value.sortOrder
                : sortOrder // ignore: cast_nullable_to_non_nullable
                    as num,
        createdBy:
            null == createdBy
                ? _value.createdBy
                : createdBy // ignore: cast_nullable_to_non_nullable
                    as String,
        status:
            null == status
                ? _value.status
                : status // ignore: cast_nullable_to_non_nullable
                    as String,
        stopId:
            freezed == stopId
                ? _value.stopId
                : stopId // ignore: cast_nullable_to_non_nullable
                    as String?,
        departureStopId:
            freezed == departureStopId
                ? _value.departureStopId
                : departureStopId // ignore: cast_nullable_to_non_nullable
                    as String?,
        arrivalStopId:
            freezed == arrivalStopId
                ? _value.arrivalStopId
                : arrivalStopId // ignore: cast_nullable_to_non_nullable
                    as String?,
        localStartDate:
            freezed == localStartDate
                ? _value.localStartDate
                : localStartDate // ignore: cast_nullable_to_non_nullable
                    as String?,
        localStartTime:
            freezed == localStartTime
                ? _value.localStartTime
                : localStartTime // ignore: cast_nullable_to_non_nullable
                    as String?,
        timezone:
            freezed == timezone
                ? _value.timezone
                : timezone // ignore: cast_nullable_to_non_nullable
                    as String?,
        localEndDate:
            freezed == localEndDate
                ? _value.localEndDate
                : localEndDate // ignore: cast_nullable_to_non_nullable
                    as String?,
        localEndTime:
            freezed == localEndTime
                ? _value.localEndTime
                : localEndTime // ignore: cast_nullable_to_non_nullable
                    as String?,
        endTimezone:
            freezed == endTimezone
                ? _value.endTimezone
                : endTimezone // ignore: cast_nullable_to_non_nullable
                    as String?,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$ScheduleItemImpl implements _ScheduleItem {
  const _$ScheduleItemImpl({
    required this.id,
    required this.tripId,
    this.placeId,
    required this.title,
    required this.description,
    required this.startAt,
    required this.endAt,
    required this.sortOrder,
    required this.createdBy,
    required this.status,
    this.stopId,
    this.departureStopId,
    this.arrivalStopId,
    this.localStartDate,
    this.localStartTime,
    this.timezone,
    this.localEndDate,
    this.localEndTime,
    this.endTimezone,
  });

  factory _$ScheduleItemImpl.fromJson(Map<String, dynamic> json) =>
      _$$ScheduleItemImplFromJson(json);

  @override
  final String id;
  @override
  final String tripId;
  @override
  final String? placeId;
  @override
  final String title;
  @override
  final String description;
  @override
  final String? startAt;
  @override
  final String? endAt;
  @override
  final num sortOrder;
  @override
  final String createdBy;
  @override
  final String status;
  @override
  final String? stopId;
  @override
  final String? departureStopId;
  @override
  final String? arrivalStopId;
  @override
  final String? localStartDate;
  @override
  final String? localStartTime;
  @override
  final String? timezone;
  @override
  final String? localEndDate;
  @override
  final String? localEndTime;
  @override
  final String? endTimezone;

  @override
  String toString() {
    return 'ScheduleItem(id: $id, tripId: $tripId, placeId: $placeId, title: $title, description: $description, startAt: $startAt, endAt: $endAt, sortOrder: $sortOrder, createdBy: $createdBy, status: $status, stopId: $stopId, departureStopId: $departureStopId, arrivalStopId: $arrivalStopId, localStartDate: $localStartDate, localStartTime: $localStartTime, timezone: $timezone, localEndDate: $localEndDate, localEndTime: $localEndTime, endTimezone: $endTimezone)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$ScheduleItemImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.placeId, placeId) || other.placeId == placeId) &&
            (identical(other.title, title) || other.title == title) &&
            (identical(other.description, description) ||
                other.description == description) &&
            (identical(other.startAt, startAt) || other.startAt == startAt) &&
            (identical(other.endAt, endAt) || other.endAt == endAt) &&
            (identical(other.sortOrder, sortOrder) ||
                other.sortOrder == sortOrder) &&
            (identical(other.createdBy, createdBy) ||
                other.createdBy == createdBy) &&
            (identical(other.status, status) || other.status == status) &&
            (identical(other.stopId, stopId) || other.stopId == stopId) &&
            (identical(other.departureStopId, departureStopId) ||
                other.departureStopId == departureStopId) &&
            (identical(other.arrivalStopId, arrivalStopId) ||
                other.arrivalStopId == arrivalStopId) &&
            (identical(other.localStartDate, localStartDate) ||
                other.localStartDate == localStartDate) &&
            (identical(other.localStartTime, localStartTime) ||
                other.localStartTime == localStartTime) &&
            (identical(other.timezone, timezone) ||
                other.timezone == timezone) &&
            (identical(other.localEndDate, localEndDate) ||
                other.localEndDate == localEndDate) &&
            (identical(other.localEndTime, localEndTime) ||
                other.localEndTime == localEndTime) &&
            (identical(other.endTimezone, endTimezone) ||
                other.endTimezone == endTimezone));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hashAll([
    runtimeType,
    id,
    tripId,
    placeId,
    title,
    description,
    startAt,
    endAt,
    sortOrder,
    createdBy,
    status,
    stopId,
    departureStopId,
    arrivalStopId,
    localStartDate,
    localStartTime,
    timezone,
    localEndDate,
    localEndTime,
    endTimezone,
  ]);

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$ScheduleItemImplCopyWith<_$ScheduleItemImpl> get copyWith =>
      __$$ScheduleItemImplCopyWithImpl<_$ScheduleItemImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$ScheduleItemImplToJson(this);
  }
}

abstract class _ScheduleItem implements ScheduleItem {
  const factory _ScheduleItem({
    required final String id,
    required final String tripId,
    final String? placeId,
    required final String title,
    required final String description,
    required final String? startAt,
    required final String? endAt,
    required final num sortOrder,
    required final String createdBy,
    required final String status,
    final String? stopId,
    final String? departureStopId,
    final String? arrivalStopId,
    final String? localStartDate,
    final String? localStartTime,
    final String? timezone,
    final String? localEndDate,
    final String? localEndTime,
    final String? endTimezone,
  }) = _$ScheduleItemImpl;

  factory _ScheduleItem.fromJson(Map<String, dynamic> json) =
      _$ScheduleItemImpl.fromJson;

  @override
  String get id;
  @override
  String get tripId;
  @override
  String? get placeId;
  @override
  String get title;
  @override
  String get description;
  @override
  String? get startAt;
  @override
  String? get endAt;
  @override
  num get sortOrder;
  @override
  String get createdBy;
  @override
  String get status;
  @override
  String? get stopId;
  @override
  String? get departureStopId;
  @override
  String? get arrivalStopId;
  @override
  String? get localStartDate;
  @override
  String? get localStartTime;
  @override
  String? get timezone;
  @override
  String? get localEndDate;
  @override
  String? get localEndTime;
  @override
  String? get endTimezone;

  /// Create a copy of ScheduleItem
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$ScheduleItemImplCopyWith<_$ScheduleItemImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

ScheduleVote _$ScheduleVoteFromJson(Map<String, dynamic> json) {
  return _ScheduleVote.fromJson(json);
}

/// @nodoc
mixin _$ScheduleVote {
  String get id => throw _privateConstructorUsedError;
  String get tripId => throw _privateConstructorUsedError;
  String get scheduleId => throw _privateConstructorUsedError;
  String get userId => throw _privateConstructorUsedError;
  bool get vote => throw _privateConstructorUsedError;
  String get createdAt => throw _privateConstructorUsedError;

  /// Serializes this ScheduleVote to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of ScheduleVote
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $ScheduleVoteCopyWith<ScheduleVote> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $ScheduleVoteCopyWith<$Res> {
  factory $ScheduleVoteCopyWith(
    ScheduleVote value,
    $Res Function(ScheduleVote) then,
  ) = _$ScheduleVoteCopyWithImpl<$Res, ScheduleVote>;
  @useResult
  $Res call({
    String id,
    String tripId,
    String scheduleId,
    String userId,
    bool vote,
    String createdAt,
  });
}

/// @nodoc
class _$ScheduleVoteCopyWithImpl<$Res, $Val extends ScheduleVote>
    implements $ScheduleVoteCopyWith<$Res> {
  _$ScheduleVoteCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of ScheduleVote
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? scheduleId = null,
    Object? userId = null,
    Object? vote = null,
    Object? createdAt = null,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            tripId:
                null == tripId
                    ? _value.tripId
                    : tripId // ignore: cast_nullable_to_non_nullable
                        as String,
            scheduleId:
                null == scheduleId
                    ? _value.scheduleId
                    : scheduleId // ignore: cast_nullable_to_non_nullable
                        as String,
            userId:
                null == userId
                    ? _value.userId
                    : userId // ignore: cast_nullable_to_non_nullable
                        as String,
            vote:
                null == vote
                    ? _value.vote
                    : vote // ignore: cast_nullable_to_non_nullable
                        as bool,
            createdAt:
                null == createdAt
                    ? _value.createdAt
                    : createdAt // ignore: cast_nullable_to_non_nullable
                        as String,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$ScheduleVoteImplCopyWith<$Res>
    implements $ScheduleVoteCopyWith<$Res> {
  factory _$$ScheduleVoteImplCopyWith(
    _$ScheduleVoteImpl value,
    $Res Function(_$ScheduleVoteImpl) then,
  ) = __$$ScheduleVoteImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String tripId,
    String scheduleId,
    String userId,
    bool vote,
    String createdAt,
  });
}

/// @nodoc
class __$$ScheduleVoteImplCopyWithImpl<$Res>
    extends _$ScheduleVoteCopyWithImpl<$Res, _$ScheduleVoteImpl>
    implements _$$ScheduleVoteImplCopyWith<$Res> {
  __$$ScheduleVoteImplCopyWithImpl(
    _$ScheduleVoteImpl _value,
    $Res Function(_$ScheduleVoteImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of ScheduleVote
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? scheduleId = null,
    Object? userId = null,
    Object? vote = null,
    Object? createdAt = null,
  }) {
    return _then(
      _$ScheduleVoteImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        tripId:
            null == tripId
                ? _value.tripId
                : tripId // ignore: cast_nullable_to_non_nullable
                    as String,
        scheduleId:
            null == scheduleId
                ? _value.scheduleId
                : scheduleId // ignore: cast_nullable_to_non_nullable
                    as String,
        userId:
            null == userId
                ? _value.userId
                : userId // ignore: cast_nullable_to_non_nullable
                    as String,
        vote:
            null == vote
                ? _value.vote
                : vote // ignore: cast_nullable_to_non_nullable
                    as bool,
        createdAt:
            null == createdAt
                ? _value.createdAt
                : createdAt // ignore: cast_nullable_to_non_nullable
                    as String,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$ScheduleVoteImpl implements _ScheduleVote {
  const _$ScheduleVoteImpl({
    required this.id,
    required this.tripId,
    required this.scheduleId,
    required this.userId,
    required this.vote,
    required this.createdAt,
  });

  factory _$ScheduleVoteImpl.fromJson(Map<String, dynamic> json) =>
      _$$ScheduleVoteImplFromJson(json);

  @override
  final String id;
  @override
  final String tripId;
  @override
  final String scheduleId;
  @override
  final String userId;
  @override
  final bool vote;
  @override
  final String createdAt;

  @override
  String toString() {
    return 'ScheduleVote(id: $id, tripId: $tripId, scheduleId: $scheduleId, userId: $userId, vote: $vote, createdAt: $createdAt)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$ScheduleVoteImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.scheduleId, scheduleId) ||
                other.scheduleId == scheduleId) &&
            (identical(other.userId, userId) || other.userId == userId) &&
            (identical(other.vote, vote) || other.vote == vote) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode =>
      Object.hash(runtimeType, id, tripId, scheduleId, userId, vote, createdAt);

  /// Create a copy of ScheduleVote
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$ScheduleVoteImplCopyWith<_$ScheduleVoteImpl> get copyWith =>
      __$$ScheduleVoteImplCopyWithImpl<_$ScheduleVoteImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$ScheduleVoteImplToJson(this);
  }
}

abstract class _ScheduleVote implements ScheduleVote {
  const factory _ScheduleVote({
    required final String id,
    required final String tripId,
    required final String scheduleId,
    required final String userId,
    required final bool vote,
    required final String createdAt,
  }) = _$ScheduleVoteImpl;

  factory _ScheduleVote.fromJson(Map<String, dynamic> json) =
      _$ScheduleVoteImpl.fromJson;

  @override
  String get id;
  @override
  String get tripId;
  @override
  String get scheduleId;
  @override
  String get userId;
  @override
  bool get vote;
  @override
  String get createdAt;

  /// Create a copy of ScheduleVote
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$ScheduleVoteImplCopyWith<_$ScheduleVoteImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

Expense _$ExpenseFromJson(Map<String, dynamic> json) {
  return _Expense.fromJson(json);
}

/// @nodoc
mixin _$Expense {
  String get id => throw _privateConstructorUsedError;
  String get tripId => throw _privateConstructorUsedError;
  String? get scheduleId => throw _privateConstructorUsedError;
  String get title => throw _privateConstructorUsedError;
  double get totalAmount => throw _privateConstructorUsedError;
  String get currency => throw _privateConstructorUsedError;
  double get fxRate => throw _privateConstructorUsedError;
  double get amountBase => throw _privateConstructorUsedError;
  String get paidBy => throw _privateConstructorUsedError;
  String get createdBy => throw _privateConstructorUsedError;
  ExpenseVisibility get visibility => throw _privateConstructorUsedError;
  String get splitType => throw _privateConstructorUsedError;
  String get expenseDate => throw _privateConstructorUsedError;
  String get note => throw _privateConstructorUsedError;
  String get payerType => throw _privateConstructorUsedError;
  String get payMethod => throw _privateConstructorUsedError;
  bool get isDeposit => throw _privateConstructorUsedError;
  List<String> get splitMembers => throw _privateConstructorUsedError;
  String? get settlementStatus =>
      throw _privateConstructorUsedError; // 신규 정산 시스템 필드
  String get paymentType => throw _privateConstructorUsedError;
  List<String> get excludedMembers => throw _privateConstructorUsedError;
  Map<String, double> get splits => throw _privateConstructorUsedError;
  Map<String, bool> get settledSplits => throw _privateConstructorUsedError;

  /// Serializes this Expense to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of Expense
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $ExpenseCopyWith<Expense> get copyWith => throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $ExpenseCopyWith<$Res> {
  factory $ExpenseCopyWith(Expense value, $Res Function(Expense) then) =
      _$ExpenseCopyWithImpl<$Res, Expense>;
  @useResult
  $Res call({
    String id,
    String tripId,
    String? scheduleId,
    String title,
    double totalAmount,
    String currency,
    double fxRate,
    double amountBase,
    String paidBy,
    String createdBy,
    ExpenseVisibility visibility,
    String splitType,
    String expenseDate,
    String note,
    String payerType,
    String payMethod,
    bool isDeposit,
    List<String> splitMembers,
    String? settlementStatus,
    String paymentType,
    List<String> excludedMembers,
    Map<String, double> splits,
    Map<String, bool> settledSplits,
  });
}

/// @nodoc
class _$ExpenseCopyWithImpl<$Res, $Val extends Expense>
    implements $ExpenseCopyWith<$Res> {
  _$ExpenseCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of Expense
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? scheduleId = freezed,
    Object? title = null,
    Object? totalAmount = null,
    Object? currency = null,
    Object? fxRate = null,
    Object? amountBase = null,
    Object? paidBy = null,
    Object? createdBy = null,
    Object? visibility = null,
    Object? splitType = null,
    Object? expenseDate = null,
    Object? note = null,
    Object? payerType = null,
    Object? payMethod = null,
    Object? isDeposit = null,
    Object? splitMembers = null,
    Object? settlementStatus = freezed,
    Object? paymentType = null,
    Object? excludedMembers = null,
    Object? splits = null,
    Object? settledSplits = null,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            tripId:
                null == tripId
                    ? _value.tripId
                    : tripId // ignore: cast_nullable_to_non_nullable
                        as String,
            scheduleId:
                freezed == scheduleId
                    ? _value.scheduleId
                    : scheduleId // ignore: cast_nullable_to_non_nullable
                        as String?,
            title:
                null == title
                    ? _value.title
                    : title // ignore: cast_nullable_to_non_nullable
                        as String,
            totalAmount:
                null == totalAmount
                    ? _value.totalAmount
                    : totalAmount // ignore: cast_nullable_to_non_nullable
                        as double,
            currency:
                null == currency
                    ? _value.currency
                    : currency // ignore: cast_nullable_to_non_nullable
                        as String,
            fxRate:
                null == fxRate
                    ? _value.fxRate
                    : fxRate // ignore: cast_nullable_to_non_nullable
                        as double,
            amountBase:
                null == amountBase
                    ? _value.amountBase
                    : amountBase // ignore: cast_nullable_to_non_nullable
                        as double,
            paidBy:
                null == paidBy
                    ? _value.paidBy
                    : paidBy // ignore: cast_nullable_to_non_nullable
                        as String,
            createdBy:
                null == createdBy
                    ? _value.createdBy
                    : createdBy // ignore: cast_nullable_to_non_nullable
                        as String,
            visibility:
                null == visibility
                    ? _value.visibility
                    : visibility // ignore: cast_nullable_to_non_nullable
                        as ExpenseVisibility,
            splitType:
                null == splitType
                    ? _value.splitType
                    : splitType // ignore: cast_nullable_to_non_nullable
                        as String,
            expenseDate:
                null == expenseDate
                    ? _value.expenseDate
                    : expenseDate // ignore: cast_nullable_to_non_nullable
                        as String,
            note:
                null == note
                    ? _value.note
                    : note // ignore: cast_nullable_to_non_nullable
                        as String,
            payerType:
                null == payerType
                    ? _value.payerType
                    : payerType // ignore: cast_nullable_to_non_nullable
                        as String,
            payMethod:
                null == payMethod
                    ? _value.payMethod
                    : payMethod // ignore: cast_nullable_to_non_nullable
                        as String,
            isDeposit:
                null == isDeposit
                    ? _value.isDeposit
                    : isDeposit // ignore: cast_nullable_to_non_nullable
                        as bool,
            splitMembers:
                null == splitMembers
                    ? _value.splitMembers
                    : splitMembers // ignore: cast_nullable_to_non_nullable
                        as List<String>,
            settlementStatus:
                freezed == settlementStatus
                    ? _value.settlementStatus
                    : settlementStatus // ignore: cast_nullable_to_non_nullable
                        as String?,
            paymentType:
                null == paymentType
                    ? _value.paymentType
                    : paymentType // ignore: cast_nullable_to_non_nullable
                        as String,
            excludedMembers:
                null == excludedMembers
                    ? _value.excludedMembers
                    : excludedMembers // ignore: cast_nullable_to_non_nullable
                        as List<String>,
            splits:
                null == splits
                    ? _value.splits
                    : splits // ignore: cast_nullable_to_non_nullable
                        as Map<String, double>,
            settledSplits:
                null == settledSplits
                    ? _value.settledSplits
                    : settledSplits // ignore: cast_nullable_to_non_nullable
                        as Map<String, bool>,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$ExpenseImplCopyWith<$Res> implements $ExpenseCopyWith<$Res> {
  factory _$$ExpenseImplCopyWith(
    _$ExpenseImpl value,
    $Res Function(_$ExpenseImpl) then,
  ) = __$$ExpenseImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String tripId,
    String? scheduleId,
    String title,
    double totalAmount,
    String currency,
    double fxRate,
    double amountBase,
    String paidBy,
    String createdBy,
    ExpenseVisibility visibility,
    String splitType,
    String expenseDate,
    String note,
    String payerType,
    String payMethod,
    bool isDeposit,
    List<String> splitMembers,
    String? settlementStatus,
    String paymentType,
    List<String> excludedMembers,
    Map<String, double> splits,
    Map<String, bool> settledSplits,
  });
}

/// @nodoc
class __$$ExpenseImplCopyWithImpl<$Res>
    extends _$ExpenseCopyWithImpl<$Res, _$ExpenseImpl>
    implements _$$ExpenseImplCopyWith<$Res> {
  __$$ExpenseImplCopyWithImpl(
    _$ExpenseImpl _value,
    $Res Function(_$ExpenseImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of Expense
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? scheduleId = freezed,
    Object? title = null,
    Object? totalAmount = null,
    Object? currency = null,
    Object? fxRate = null,
    Object? amountBase = null,
    Object? paidBy = null,
    Object? createdBy = null,
    Object? visibility = null,
    Object? splitType = null,
    Object? expenseDate = null,
    Object? note = null,
    Object? payerType = null,
    Object? payMethod = null,
    Object? isDeposit = null,
    Object? splitMembers = null,
    Object? settlementStatus = freezed,
    Object? paymentType = null,
    Object? excludedMembers = null,
    Object? splits = null,
    Object? settledSplits = null,
  }) {
    return _then(
      _$ExpenseImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        tripId:
            null == tripId
                ? _value.tripId
                : tripId // ignore: cast_nullable_to_non_nullable
                    as String,
        scheduleId:
            freezed == scheduleId
                ? _value.scheduleId
                : scheduleId // ignore: cast_nullable_to_non_nullable
                    as String?,
        title:
            null == title
                ? _value.title
                : title // ignore: cast_nullable_to_non_nullable
                    as String,
        totalAmount:
            null == totalAmount
                ? _value.totalAmount
                : totalAmount // ignore: cast_nullable_to_non_nullable
                    as double,
        currency:
            null == currency
                ? _value.currency
                : currency // ignore: cast_nullable_to_non_nullable
                    as String,
        fxRate:
            null == fxRate
                ? _value.fxRate
                : fxRate // ignore: cast_nullable_to_non_nullable
                    as double,
        amountBase:
            null == amountBase
                ? _value.amountBase
                : amountBase // ignore: cast_nullable_to_non_nullable
                    as double,
        paidBy:
            null == paidBy
                ? _value.paidBy
                : paidBy // ignore: cast_nullable_to_non_nullable
                    as String,
        createdBy:
            null == createdBy
                ? _value.createdBy
                : createdBy // ignore: cast_nullable_to_non_nullable
                    as String,
        visibility:
            null == visibility
                ? _value.visibility
                : visibility // ignore: cast_nullable_to_non_nullable
                    as ExpenseVisibility,
        splitType:
            null == splitType
                ? _value.splitType
                : splitType // ignore: cast_nullable_to_non_nullable
                    as String,
        expenseDate:
            null == expenseDate
                ? _value.expenseDate
                : expenseDate // ignore: cast_nullable_to_non_nullable
                    as String,
        note:
            null == note
                ? _value.note
                : note // ignore: cast_nullable_to_non_nullable
                    as String,
        payerType:
            null == payerType
                ? _value.payerType
                : payerType // ignore: cast_nullable_to_non_nullable
                    as String,
        payMethod:
            null == payMethod
                ? _value.payMethod
                : payMethod // ignore: cast_nullable_to_non_nullable
                    as String,
        isDeposit:
            null == isDeposit
                ? _value.isDeposit
                : isDeposit // ignore: cast_nullable_to_non_nullable
                    as bool,
        splitMembers:
            null == splitMembers
                ? _value._splitMembers
                : splitMembers // ignore: cast_nullable_to_non_nullable
                    as List<String>,
        settlementStatus:
            freezed == settlementStatus
                ? _value.settlementStatus
                : settlementStatus // ignore: cast_nullable_to_non_nullable
                    as String?,
        paymentType:
            null == paymentType
                ? _value.paymentType
                : paymentType // ignore: cast_nullable_to_non_nullable
                    as String,
        excludedMembers:
            null == excludedMembers
                ? _value._excludedMembers
                : excludedMembers // ignore: cast_nullable_to_non_nullable
                    as List<String>,
        splits:
            null == splits
                ? _value._splits
                : splits // ignore: cast_nullable_to_non_nullable
                    as Map<String, double>,
        settledSplits:
            null == settledSplits
                ? _value._settledSplits
                : settledSplits // ignore: cast_nullable_to_non_nullable
                    as Map<String, bool>,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$ExpenseImpl implements _Expense {
  const _$ExpenseImpl({
    required this.id,
    required this.tripId,
    this.scheduleId,
    required this.title,
    required this.totalAmount,
    required this.currency,
    required this.fxRate,
    required this.amountBase,
    required this.paidBy,
    required this.createdBy,
    required this.visibility,
    required this.splitType,
    required this.expenseDate,
    required this.note,
    required this.payerType,
    required this.payMethod,
    required this.isDeposit,
    required final List<String> splitMembers,
    this.settlementStatus,
    this.paymentType = 'personal',
    final List<String> excludedMembers = const [],
    final Map<String, double> splits = const {},
    final Map<String, bool> settledSplits = const {},
  }) : _splitMembers = splitMembers,
       _excludedMembers = excludedMembers,
       _splits = splits,
       _settledSplits = settledSplits;

  factory _$ExpenseImpl.fromJson(Map<String, dynamic> json) =>
      _$$ExpenseImplFromJson(json);

  @override
  final String id;
  @override
  final String tripId;
  @override
  final String? scheduleId;
  @override
  final String title;
  @override
  final double totalAmount;
  @override
  final String currency;
  @override
  final double fxRate;
  @override
  final double amountBase;
  @override
  final String paidBy;
  @override
  final String createdBy;
  @override
  final ExpenseVisibility visibility;
  @override
  final String splitType;
  @override
  final String expenseDate;
  @override
  final String note;
  @override
  final String payerType;
  @override
  final String payMethod;
  @override
  final bool isDeposit;
  final List<String> _splitMembers;
  @override
  List<String> get splitMembers {
    if (_splitMembers is EqualUnmodifiableListView) return _splitMembers;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_splitMembers);
  }

  @override
  final String? settlementStatus;
  // 신규 정산 시스템 필드
  @override
  @JsonKey()
  final String paymentType;
  final List<String> _excludedMembers;
  @override
  @JsonKey()
  List<String> get excludedMembers {
    if (_excludedMembers is EqualUnmodifiableListView) return _excludedMembers;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_excludedMembers);
  }

  final Map<String, double> _splits;
  @override
  @JsonKey()
  Map<String, double> get splits {
    if (_splits is EqualUnmodifiableMapView) return _splits;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableMapView(_splits);
  }

  final Map<String, bool> _settledSplits;
  @override
  @JsonKey()
  Map<String, bool> get settledSplits {
    if (_settledSplits is EqualUnmodifiableMapView) return _settledSplits;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableMapView(_settledSplits);
  }

  @override
  String toString() {
    return 'Expense(id: $id, tripId: $tripId, scheduleId: $scheduleId, title: $title, totalAmount: $totalAmount, currency: $currency, fxRate: $fxRate, amountBase: $amountBase, paidBy: $paidBy, createdBy: $createdBy, visibility: $visibility, splitType: $splitType, expenseDate: $expenseDate, note: $note, payerType: $payerType, payMethod: $payMethod, isDeposit: $isDeposit, splitMembers: $splitMembers, settlementStatus: $settlementStatus, paymentType: $paymentType, excludedMembers: $excludedMembers, splits: $splits, settledSplits: $settledSplits)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$ExpenseImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.scheduleId, scheduleId) ||
                other.scheduleId == scheduleId) &&
            (identical(other.title, title) || other.title == title) &&
            (identical(other.totalAmount, totalAmount) ||
                other.totalAmount == totalAmount) &&
            (identical(other.currency, currency) ||
                other.currency == currency) &&
            (identical(other.fxRate, fxRate) || other.fxRate == fxRate) &&
            (identical(other.amountBase, amountBase) ||
                other.amountBase == amountBase) &&
            (identical(other.paidBy, paidBy) || other.paidBy == paidBy) &&
            (identical(other.createdBy, createdBy) ||
                other.createdBy == createdBy) &&
            (identical(other.visibility, visibility) ||
                other.visibility == visibility) &&
            (identical(other.splitType, splitType) ||
                other.splitType == splitType) &&
            (identical(other.expenseDate, expenseDate) ||
                other.expenseDate == expenseDate) &&
            (identical(other.note, note) || other.note == note) &&
            (identical(other.payerType, payerType) ||
                other.payerType == payerType) &&
            (identical(other.payMethod, payMethod) ||
                other.payMethod == payMethod) &&
            (identical(other.isDeposit, isDeposit) ||
                other.isDeposit == isDeposit) &&
            const DeepCollectionEquality().equals(
              other._splitMembers,
              _splitMembers,
            ) &&
            (identical(other.settlementStatus, settlementStatus) ||
                other.settlementStatus == settlementStatus) &&
            (identical(other.paymentType, paymentType) ||
                other.paymentType == paymentType) &&
            const DeepCollectionEquality().equals(
              other._excludedMembers,
              _excludedMembers,
            ) &&
            const DeepCollectionEquality().equals(other._splits, _splits) &&
            const DeepCollectionEquality().equals(
              other._settledSplits,
              _settledSplits,
            ));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hashAll([
    runtimeType,
    id,
    tripId,
    scheduleId,
    title,
    totalAmount,
    currency,
    fxRate,
    amountBase,
    paidBy,
    createdBy,
    visibility,
    splitType,
    expenseDate,
    note,
    payerType,
    payMethod,
    isDeposit,
    const DeepCollectionEquality().hash(_splitMembers),
    settlementStatus,
    paymentType,
    const DeepCollectionEquality().hash(_excludedMembers),
    const DeepCollectionEquality().hash(_splits),
    const DeepCollectionEquality().hash(_settledSplits),
  ]);

  /// Create a copy of Expense
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$ExpenseImplCopyWith<_$ExpenseImpl> get copyWith =>
      __$$ExpenseImplCopyWithImpl<_$ExpenseImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$ExpenseImplToJson(this);
  }
}

abstract class _Expense implements Expense {
  const factory _Expense({
    required final String id,
    required final String tripId,
    final String? scheduleId,
    required final String title,
    required final double totalAmount,
    required final String currency,
    required final double fxRate,
    required final double amountBase,
    required final String paidBy,
    required final String createdBy,
    required final ExpenseVisibility visibility,
    required final String splitType,
    required final String expenseDate,
    required final String note,
    required final String payerType,
    required final String payMethod,
    required final bool isDeposit,
    required final List<String> splitMembers,
    final String? settlementStatus,
    final String paymentType,
    final List<String> excludedMembers,
    final Map<String, double> splits,
    final Map<String, bool> settledSplits,
  }) = _$ExpenseImpl;

  factory _Expense.fromJson(Map<String, dynamic> json) = _$ExpenseImpl.fromJson;

  @override
  String get id;
  @override
  String get tripId;
  @override
  String? get scheduleId;
  @override
  String get title;
  @override
  double get totalAmount;
  @override
  String get currency;
  @override
  double get fxRate;
  @override
  double get amountBase;
  @override
  String get paidBy;
  @override
  String get createdBy;
  @override
  ExpenseVisibility get visibility;
  @override
  String get splitType;
  @override
  String get expenseDate;
  @override
  String get note;
  @override
  String get payerType;
  @override
  String get payMethod;
  @override
  bool get isDeposit;
  @override
  List<String> get splitMembers;
  @override
  String? get settlementStatus; // 신규 정산 시스템 필드
  @override
  String get paymentType;
  @override
  List<String> get excludedMembers;
  @override
  Map<String, double> get splits;
  @override
  Map<String, bool> get settledSplits;

  /// Create a copy of Expense
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$ExpenseImplCopyWith<_$ExpenseImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

Photo _$PhotoFromJson(Map<String, dynamic> json) {
  return _Photo.fromJson(json);
}

/// @nodoc
mixin _$Photo {
  String get id => throw _privateConstructorUsedError;
  String get tripId => throw _privateConstructorUsedError;
  String? get scheduleId => throw _privateConstructorUsedError;
  String get storagePath => throw _privateConstructorUsedError;
  String get uploadedBy => throw _privateConstructorUsedError;
  String get uploadedAt => throw _privateConstructorUsedError;
  double? get lat => throw _privateConstructorUsedError;
  double? get lng => throw _privateConstructorUsedError;
  String? get takenAt => throw _privateConstructorUsedError;
  String get displayUrl => throw _privateConstructorUsedError;
  String get thumbnailUrl => throw _privateConstructorUsedError;

  /// Serializes this Photo to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of Photo
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $PhotoCopyWith<Photo> get copyWith => throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $PhotoCopyWith<$Res> {
  factory $PhotoCopyWith(Photo value, $Res Function(Photo) then) =
      _$PhotoCopyWithImpl<$Res, Photo>;
  @useResult
  $Res call({
    String id,
    String tripId,
    String? scheduleId,
    String storagePath,
    String uploadedBy,
    String uploadedAt,
    double? lat,
    double? lng,
    String? takenAt,
    String displayUrl,
    String thumbnailUrl,
  });
}

/// @nodoc
class _$PhotoCopyWithImpl<$Res, $Val extends Photo>
    implements $PhotoCopyWith<$Res> {
  _$PhotoCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of Photo
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? scheduleId = freezed,
    Object? storagePath = null,
    Object? uploadedBy = null,
    Object? uploadedAt = null,
    Object? lat = freezed,
    Object? lng = freezed,
    Object? takenAt = freezed,
    Object? displayUrl = null,
    Object? thumbnailUrl = null,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            tripId:
                null == tripId
                    ? _value.tripId
                    : tripId // ignore: cast_nullable_to_non_nullable
                        as String,
            scheduleId:
                freezed == scheduleId
                    ? _value.scheduleId
                    : scheduleId // ignore: cast_nullable_to_non_nullable
                        as String?,
            storagePath:
                null == storagePath
                    ? _value.storagePath
                    : storagePath // ignore: cast_nullable_to_non_nullable
                        as String,
            uploadedBy:
                null == uploadedBy
                    ? _value.uploadedBy
                    : uploadedBy // ignore: cast_nullable_to_non_nullable
                        as String,
            uploadedAt:
                null == uploadedAt
                    ? _value.uploadedAt
                    : uploadedAt // ignore: cast_nullable_to_non_nullable
                        as String,
            lat:
                freezed == lat
                    ? _value.lat
                    : lat // ignore: cast_nullable_to_non_nullable
                        as double?,
            lng:
                freezed == lng
                    ? _value.lng
                    : lng // ignore: cast_nullable_to_non_nullable
                        as double?,
            takenAt:
                freezed == takenAt
                    ? _value.takenAt
                    : takenAt // ignore: cast_nullable_to_non_nullable
                        as String?,
            displayUrl:
                null == displayUrl
                    ? _value.displayUrl
                    : displayUrl // ignore: cast_nullable_to_non_nullable
                        as String,
            thumbnailUrl:
                null == thumbnailUrl
                    ? _value.thumbnailUrl
                    : thumbnailUrl // ignore: cast_nullable_to_non_nullable
                        as String,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$PhotoImplCopyWith<$Res> implements $PhotoCopyWith<$Res> {
  factory _$$PhotoImplCopyWith(
    _$PhotoImpl value,
    $Res Function(_$PhotoImpl) then,
  ) = __$$PhotoImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String tripId,
    String? scheduleId,
    String storagePath,
    String uploadedBy,
    String uploadedAt,
    double? lat,
    double? lng,
    String? takenAt,
    String displayUrl,
    String thumbnailUrl,
  });
}

/// @nodoc
class __$$PhotoImplCopyWithImpl<$Res>
    extends _$PhotoCopyWithImpl<$Res, _$PhotoImpl>
    implements _$$PhotoImplCopyWith<$Res> {
  __$$PhotoImplCopyWithImpl(
    _$PhotoImpl _value,
    $Res Function(_$PhotoImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of Photo
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? scheduleId = freezed,
    Object? storagePath = null,
    Object? uploadedBy = null,
    Object? uploadedAt = null,
    Object? lat = freezed,
    Object? lng = freezed,
    Object? takenAt = freezed,
    Object? displayUrl = null,
    Object? thumbnailUrl = null,
  }) {
    return _then(
      _$PhotoImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        tripId:
            null == tripId
                ? _value.tripId
                : tripId // ignore: cast_nullable_to_non_nullable
                    as String,
        scheduleId:
            freezed == scheduleId
                ? _value.scheduleId
                : scheduleId // ignore: cast_nullable_to_non_nullable
                    as String?,
        storagePath:
            null == storagePath
                ? _value.storagePath
                : storagePath // ignore: cast_nullable_to_non_nullable
                    as String,
        uploadedBy:
            null == uploadedBy
                ? _value.uploadedBy
                : uploadedBy // ignore: cast_nullable_to_non_nullable
                    as String,
        uploadedAt:
            null == uploadedAt
                ? _value.uploadedAt
                : uploadedAt // ignore: cast_nullable_to_non_nullable
                    as String,
        lat:
            freezed == lat
                ? _value.lat
                : lat // ignore: cast_nullable_to_non_nullable
                    as double?,
        lng:
            freezed == lng
                ? _value.lng
                : lng // ignore: cast_nullable_to_non_nullable
                    as double?,
        takenAt:
            freezed == takenAt
                ? _value.takenAt
                : takenAt // ignore: cast_nullable_to_non_nullable
                    as String?,
        displayUrl:
            null == displayUrl
                ? _value.displayUrl
                : displayUrl // ignore: cast_nullable_to_non_nullable
                    as String,
        thumbnailUrl:
            null == thumbnailUrl
                ? _value.thumbnailUrl
                : thumbnailUrl // ignore: cast_nullable_to_non_nullable
                    as String,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$PhotoImpl implements _Photo {
  const _$PhotoImpl({
    required this.id,
    required this.tripId,
    this.scheduleId,
    required this.storagePath,
    required this.uploadedBy,
    required this.uploadedAt,
    required this.lat,
    required this.lng,
    required this.takenAt,
    required this.displayUrl,
    required this.thumbnailUrl,
  });

  factory _$PhotoImpl.fromJson(Map<String, dynamic> json) =>
      _$$PhotoImplFromJson(json);

  @override
  final String id;
  @override
  final String tripId;
  @override
  final String? scheduleId;
  @override
  final String storagePath;
  @override
  final String uploadedBy;
  @override
  final String uploadedAt;
  @override
  final double? lat;
  @override
  final double? lng;
  @override
  final String? takenAt;
  @override
  final String displayUrl;
  @override
  final String thumbnailUrl;

  @override
  String toString() {
    return 'Photo(id: $id, tripId: $tripId, scheduleId: $scheduleId, storagePath: $storagePath, uploadedBy: $uploadedBy, uploadedAt: $uploadedAt, lat: $lat, lng: $lng, takenAt: $takenAt, displayUrl: $displayUrl, thumbnailUrl: $thumbnailUrl)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$PhotoImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.scheduleId, scheduleId) ||
                other.scheduleId == scheduleId) &&
            (identical(other.storagePath, storagePath) ||
                other.storagePath == storagePath) &&
            (identical(other.uploadedBy, uploadedBy) ||
                other.uploadedBy == uploadedBy) &&
            (identical(other.uploadedAt, uploadedAt) ||
                other.uploadedAt == uploadedAt) &&
            (identical(other.lat, lat) || other.lat == lat) &&
            (identical(other.lng, lng) || other.lng == lng) &&
            (identical(other.takenAt, takenAt) || other.takenAt == takenAt) &&
            (identical(other.displayUrl, displayUrl) ||
                other.displayUrl == displayUrl) &&
            (identical(other.thumbnailUrl, thumbnailUrl) ||
                other.thumbnailUrl == thumbnailUrl));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(
    runtimeType,
    id,
    tripId,
    scheduleId,
    storagePath,
    uploadedBy,
    uploadedAt,
    lat,
    lng,
    takenAt,
    displayUrl,
    thumbnailUrl,
  );

  /// Create a copy of Photo
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$PhotoImplCopyWith<_$PhotoImpl> get copyWith =>
      __$$PhotoImplCopyWithImpl<_$PhotoImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$PhotoImplToJson(this);
  }
}

abstract class _Photo implements Photo {
  const factory _Photo({
    required final String id,
    required final String tripId,
    final String? scheduleId,
    required final String storagePath,
    required final String uploadedBy,
    required final String uploadedAt,
    required final double? lat,
    required final double? lng,
    required final String? takenAt,
    required final String displayUrl,
    required final String thumbnailUrl,
  }) = _$PhotoImpl;

  factory _Photo.fromJson(Map<String, dynamic> json) = _$PhotoImpl.fromJson;

  @override
  String get id;
  @override
  String get tripId;
  @override
  String? get scheduleId;
  @override
  String get storagePath;
  @override
  String get uploadedBy;
  @override
  String get uploadedAt;
  @override
  double? get lat;
  @override
  double? get lng;
  @override
  String? get takenAt;
  @override
  String get displayUrl;
  @override
  String get thumbnailUrl;

  /// Create a copy of Photo
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$PhotoImplCopyWith<_$PhotoImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

TripWorkspace _$TripWorkspaceFromJson(Map<String, dynamic> json) {
  return _TripWorkspace.fromJson(json);
}

/// @nodoc
mixin _$TripWorkspace {
  Trip get trip => throw _privateConstructorUsedError;
  List<TripMember> get members => throw _privateConstructorUsedError;
  List<Place> get places => throw _privateConstructorUsedError;
  List<ScheduleItem> get schedules => throw _privateConstructorUsedError;
  List<Expense> get expenses => throw _privateConstructorUsedError;
  List<Photo> get photos => throw _privateConstructorUsedError;
  List<ScheduleVote> get scheduleVotes => throw _privateConstructorUsedError;
  List<ShoppingItem> get shoppingItems => throw _privateConstructorUsedError;

  /// Serializes this TripWorkspace to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of TripWorkspace
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $TripWorkspaceCopyWith<TripWorkspace> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $TripWorkspaceCopyWith<$Res> {
  factory $TripWorkspaceCopyWith(
    TripWorkspace value,
    $Res Function(TripWorkspace) then,
  ) = _$TripWorkspaceCopyWithImpl<$Res, TripWorkspace>;
  @useResult
  $Res call({
    Trip trip,
    List<TripMember> members,
    List<Place> places,
    List<ScheduleItem> schedules,
    List<Expense> expenses,
    List<Photo> photos,
    List<ScheduleVote> scheduleVotes,
    List<ShoppingItem> shoppingItems,
  });

  $TripCopyWith<$Res> get trip;
}

/// @nodoc
class _$TripWorkspaceCopyWithImpl<$Res, $Val extends TripWorkspace>
    implements $TripWorkspaceCopyWith<$Res> {
  _$TripWorkspaceCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of TripWorkspace
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? trip = null,
    Object? members = null,
    Object? places = null,
    Object? schedules = null,
    Object? expenses = null,
    Object? photos = null,
    Object? scheduleVotes = null,
    Object? shoppingItems = null,
  }) {
    return _then(
      _value.copyWith(
            trip:
                null == trip
                    ? _value.trip
                    : trip // ignore: cast_nullable_to_non_nullable
                        as Trip,
            members:
                null == members
                    ? _value.members
                    : members // ignore: cast_nullable_to_non_nullable
                        as List<TripMember>,
            places:
                null == places
                    ? _value.places
                    : places // ignore: cast_nullable_to_non_nullable
                        as List<Place>,
            schedules:
                null == schedules
                    ? _value.schedules
                    : schedules // ignore: cast_nullable_to_non_nullable
                        as List<ScheduleItem>,
            expenses:
                null == expenses
                    ? _value.expenses
                    : expenses // ignore: cast_nullable_to_non_nullable
                        as List<Expense>,
            photos:
                null == photos
                    ? _value.photos
                    : photos // ignore: cast_nullable_to_non_nullable
                        as List<Photo>,
            scheduleVotes:
                null == scheduleVotes
                    ? _value.scheduleVotes
                    : scheduleVotes // ignore: cast_nullable_to_non_nullable
                        as List<ScheduleVote>,
            shoppingItems:
                null == shoppingItems
                    ? _value.shoppingItems
                    : shoppingItems // ignore: cast_nullable_to_non_nullable
                        as List<ShoppingItem>,
          )
          as $Val,
    );
  }

  /// Create a copy of TripWorkspace
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $TripCopyWith<$Res> get trip {
    return $TripCopyWith<$Res>(_value.trip, (value) {
      return _then(_value.copyWith(trip: value) as $Val);
    });
  }
}

/// @nodoc
abstract class _$$TripWorkspaceImplCopyWith<$Res>
    implements $TripWorkspaceCopyWith<$Res> {
  factory _$$TripWorkspaceImplCopyWith(
    _$TripWorkspaceImpl value,
    $Res Function(_$TripWorkspaceImpl) then,
  ) = __$$TripWorkspaceImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    Trip trip,
    List<TripMember> members,
    List<Place> places,
    List<ScheduleItem> schedules,
    List<Expense> expenses,
    List<Photo> photos,
    List<ScheduleVote> scheduleVotes,
    List<ShoppingItem> shoppingItems,
  });

  @override
  $TripCopyWith<$Res> get trip;
}

/// @nodoc
class __$$TripWorkspaceImplCopyWithImpl<$Res>
    extends _$TripWorkspaceCopyWithImpl<$Res, _$TripWorkspaceImpl>
    implements _$$TripWorkspaceImplCopyWith<$Res> {
  __$$TripWorkspaceImplCopyWithImpl(
    _$TripWorkspaceImpl _value,
    $Res Function(_$TripWorkspaceImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of TripWorkspace
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? trip = null,
    Object? members = null,
    Object? places = null,
    Object? schedules = null,
    Object? expenses = null,
    Object? photos = null,
    Object? scheduleVotes = null,
    Object? shoppingItems = null,
  }) {
    return _then(
      _$TripWorkspaceImpl(
        trip:
            null == trip
                ? _value.trip
                : trip // ignore: cast_nullable_to_non_nullable
                    as Trip,
        members:
            null == members
                ? _value._members
                : members // ignore: cast_nullable_to_non_nullable
                    as List<TripMember>,
        places:
            null == places
                ? _value._places
                : places // ignore: cast_nullable_to_non_nullable
                    as List<Place>,
        schedules:
            null == schedules
                ? _value._schedules
                : schedules // ignore: cast_nullable_to_non_nullable
                    as List<ScheduleItem>,
        expenses:
            null == expenses
                ? _value._expenses
                : expenses // ignore: cast_nullable_to_non_nullable
                    as List<Expense>,
        photos:
            null == photos
                ? _value._photos
                : photos // ignore: cast_nullable_to_non_nullable
                    as List<Photo>,
        scheduleVotes:
            null == scheduleVotes
                ? _value._scheduleVotes
                : scheduleVotes // ignore: cast_nullable_to_non_nullable
                    as List<ScheduleVote>,
        shoppingItems:
            null == shoppingItems
                ? _value._shoppingItems
                : shoppingItems // ignore: cast_nullable_to_non_nullable
                    as List<ShoppingItem>,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$TripWorkspaceImpl implements _TripWorkspace {
  const _$TripWorkspaceImpl({
    required this.trip,
    required final List<TripMember> members,
    required final List<Place> places,
    required final List<ScheduleItem> schedules,
    required final List<Expense> expenses,
    required final List<Photo> photos,
    required final List<ScheduleVote> scheduleVotes,
    required final List<ShoppingItem> shoppingItems,
  }) : _members = members,
       _places = places,
       _schedules = schedules,
       _expenses = expenses,
       _photos = photos,
       _scheduleVotes = scheduleVotes,
       _shoppingItems = shoppingItems;

  factory _$TripWorkspaceImpl.fromJson(Map<String, dynamic> json) =>
      _$$TripWorkspaceImplFromJson(json);

  @override
  final Trip trip;
  final List<TripMember> _members;
  @override
  List<TripMember> get members {
    if (_members is EqualUnmodifiableListView) return _members;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_members);
  }

  final List<Place> _places;
  @override
  List<Place> get places {
    if (_places is EqualUnmodifiableListView) return _places;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_places);
  }

  final List<ScheduleItem> _schedules;
  @override
  List<ScheduleItem> get schedules {
    if (_schedules is EqualUnmodifiableListView) return _schedules;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_schedules);
  }

  final List<Expense> _expenses;
  @override
  List<Expense> get expenses {
    if (_expenses is EqualUnmodifiableListView) return _expenses;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_expenses);
  }

  final List<Photo> _photos;
  @override
  List<Photo> get photos {
    if (_photos is EqualUnmodifiableListView) return _photos;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_photos);
  }

  final List<ScheduleVote> _scheduleVotes;
  @override
  List<ScheduleVote> get scheduleVotes {
    if (_scheduleVotes is EqualUnmodifiableListView) return _scheduleVotes;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_scheduleVotes);
  }

  final List<ShoppingItem> _shoppingItems;
  @override
  List<ShoppingItem> get shoppingItems {
    if (_shoppingItems is EqualUnmodifiableListView) return _shoppingItems;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_shoppingItems);
  }

  @override
  String toString() {
    return 'TripWorkspace(trip: $trip, members: $members, places: $places, schedules: $schedules, expenses: $expenses, photos: $photos, scheduleVotes: $scheduleVotes, shoppingItems: $shoppingItems)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$TripWorkspaceImpl &&
            (identical(other.trip, trip) || other.trip == trip) &&
            const DeepCollectionEquality().equals(other._members, _members) &&
            const DeepCollectionEquality().equals(other._places, _places) &&
            const DeepCollectionEquality().equals(
              other._schedules,
              _schedules,
            ) &&
            const DeepCollectionEquality().equals(other._expenses, _expenses) &&
            const DeepCollectionEquality().equals(other._photos, _photos) &&
            const DeepCollectionEquality().equals(
              other._scheduleVotes,
              _scheduleVotes,
            ) &&
            const DeepCollectionEquality().equals(
              other._shoppingItems,
              _shoppingItems,
            ));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(
    runtimeType,
    trip,
    const DeepCollectionEquality().hash(_members),
    const DeepCollectionEquality().hash(_places),
    const DeepCollectionEquality().hash(_schedules),
    const DeepCollectionEquality().hash(_expenses),
    const DeepCollectionEquality().hash(_photos),
    const DeepCollectionEquality().hash(_scheduleVotes),
    const DeepCollectionEquality().hash(_shoppingItems),
  );

  /// Create a copy of TripWorkspace
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$TripWorkspaceImplCopyWith<_$TripWorkspaceImpl> get copyWith =>
      __$$TripWorkspaceImplCopyWithImpl<_$TripWorkspaceImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$TripWorkspaceImplToJson(this);
  }
}

abstract class _TripWorkspace implements TripWorkspace {
  const factory _TripWorkspace({
    required final Trip trip,
    required final List<TripMember> members,
    required final List<Place> places,
    required final List<ScheduleItem> schedules,
    required final List<Expense> expenses,
    required final List<Photo> photos,
    required final List<ScheduleVote> scheduleVotes,
    required final List<ShoppingItem> shoppingItems,
  }) = _$TripWorkspaceImpl;

  factory _TripWorkspace.fromJson(Map<String, dynamic> json) =
      _$TripWorkspaceImpl.fromJson;

  @override
  Trip get trip;
  @override
  List<TripMember> get members;
  @override
  List<Place> get places;
  @override
  List<ScheduleItem> get schedules;
  @override
  List<Expense> get expenses;
  @override
  List<Photo> get photos;
  @override
  List<ScheduleVote> get scheduleVotes;
  @override
  List<ShoppingItem> get shoppingItems;

  /// Create a copy of TripWorkspace
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$TripWorkspaceImplCopyWith<_$TripWorkspaceImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

ShoppingItem _$ShoppingItemFromJson(Map<String, dynamic> json) {
  return _ShoppingItem.fromJson(json);
}

/// @nodoc
mixin _$ShoppingItem {
  String get id => throw _privateConstructorUsedError;
  String get tripId => throw _privateConstructorUsedError;
  String get name => throw _privateConstructorUsedError;
  String get category => throw _privateConstructorUsedError;
  double? get targetPrice => throw _privateConstructorUsedError;
  double? get actualPrice => throw _privateConstructorUsedError;
  String? get targetPriceText => throw _privateConstructorUsedError;
  String? get actualPriceText => throw _privateConstructorUsedError;
  String get currency => throw _privateConstructorUsedError;
  String? get memo => throw _privateConstructorUsedError;
  String? get imageUrl => throw _privateConstructorUsedError;
  bool get isPurchased => throw _privateConstructorUsedError;
  String get createdBy => throw _privateConstructorUsedError;
  String get createdAt => throw _privateConstructorUsedError;
  String get updatedAt => throw _privateConstructorUsedError;

  /// Serializes this ShoppingItem to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of ShoppingItem
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $ShoppingItemCopyWith<ShoppingItem> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $ShoppingItemCopyWith<$Res> {
  factory $ShoppingItemCopyWith(
    ShoppingItem value,
    $Res Function(ShoppingItem) then,
  ) = _$ShoppingItemCopyWithImpl<$Res, ShoppingItem>;
  @useResult
  $Res call({
    String id,
    String tripId,
    String name,
    String category,
    double? targetPrice,
    double? actualPrice,
    String? targetPriceText,
    String? actualPriceText,
    String currency,
    String? memo,
    String? imageUrl,
    bool isPurchased,
    String createdBy,
    String createdAt,
    String updatedAt,
  });
}

/// @nodoc
class _$ShoppingItemCopyWithImpl<$Res, $Val extends ShoppingItem>
    implements $ShoppingItemCopyWith<$Res> {
  _$ShoppingItemCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of ShoppingItem
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? name = null,
    Object? category = null,
    Object? targetPrice = freezed,
    Object? actualPrice = freezed,
    Object? targetPriceText = freezed,
    Object? actualPriceText = freezed,
    Object? currency = null,
    Object? memo = freezed,
    Object? imageUrl = freezed,
    Object? isPurchased = null,
    Object? createdBy = null,
    Object? createdAt = null,
    Object? updatedAt = null,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            tripId:
                null == tripId
                    ? _value.tripId
                    : tripId // ignore: cast_nullable_to_non_nullable
                        as String,
            name:
                null == name
                    ? _value.name
                    : name // ignore: cast_nullable_to_non_nullable
                        as String,
            category:
                null == category
                    ? _value.category
                    : category // ignore: cast_nullable_to_non_nullable
                        as String,
            targetPrice:
                freezed == targetPrice
                    ? _value.targetPrice
                    : targetPrice // ignore: cast_nullable_to_non_nullable
                        as double?,
            actualPrice:
                freezed == actualPrice
                    ? _value.actualPrice
                    : actualPrice // ignore: cast_nullable_to_non_nullable
                        as double?,
            targetPriceText:
                freezed == targetPriceText
                    ? _value.targetPriceText
                    : targetPriceText // ignore: cast_nullable_to_non_nullable
                        as String?,
            actualPriceText:
                freezed == actualPriceText
                    ? _value.actualPriceText
                    : actualPriceText // ignore: cast_nullable_to_non_nullable
                        as String?,
            currency:
                null == currency
                    ? _value.currency
                    : currency // ignore: cast_nullable_to_non_nullable
                        as String,
            memo:
                freezed == memo
                    ? _value.memo
                    : memo // ignore: cast_nullable_to_non_nullable
                        as String?,
            imageUrl:
                freezed == imageUrl
                    ? _value.imageUrl
                    : imageUrl // ignore: cast_nullable_to_non_nullable
                        as String?,
            isPurchased:
                null == isPurchased
                    ? _value.isPurchased
                    : isPurchased // ignore: cast_nullable_to_non_nullable
                        as bool,
            createdBy:
                null == createdBy
                    ? _value.createdBy
                    : createdBy // ignore: cast_nullable_to_non_nullable
                        as String,
            createdAt:
                null == createdAt
                    ? _value.createdAt
                    : createdAt // ignore: cast_nullable_to_non_nullable
                        as String,
            updatedAt:
                null == updatedAt
                    ? _value.updatedAt
                    : updatedAt // ignore: cast_nullable_to_non_nullable
                        as String,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$ShoppingItemImplCopyWith<$Res>
    implements $ShoppingItemCopyWith<$Res> {
  factory _$$ShoppingItemImplCopyWith(
    _$ShoppingItemImpl value,
    $Res Function(_$ShoppingItemImpl) then,
  ) = __$$ShoppingItemImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String tripId,
    String name,
    String category,
    double? targetPrice,
    double? actualPrice,
    String? targetPriceText,
    String? actualPriceText,
    String currency,
    String? memo,
    String? imageUrl,
    bool isPurchased,
    String createdBy,
    String createdAt,
    String updatedAt,
  });
}

/// @nodoc
class __$$ShoppingItemImplCopyWithImpl<$Res>
    extends _$ShoppingItemCopyWithImpl<$Res, _$ShoppingItemImpl>
    implements _$$ShoppingItemImplCopyWith<$Res> {
  __$$ShoppingItemImplCopyWithImpl(
    _$ShoppingItemImpl _value,
    $Res Function(_$ShoppingItemImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of ShoppingItem
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? name = null,
    Object? category = null,
    Object? targetPrice = freezed,
    Object? actualPrice = freezed,
    Object? targetPriceText = freezed,
    Object? actualPriceText = freezed,
    Object? currency = null,
    Object? memo = freezed,
    Object? imageUrl = freezed,
    Object? isPurchased = null,
    Object? createdBy = null,
    Object? createdAt = null,
    Object? updatedAt = null,
  }) {
    return _then(
      _$ShoppingItemImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        tripId:
            null == tripId
                ? _value.tripId
                : tripId // ignore: cast_nullable_to_non_nullable
                    as String,
        name:
            null == name
                ? _value.name
                : name // ignore: cast_nullable_to_non_nullable
                    as String,
        category:
            null == category
                ? _value.category
                : category // ignore: cast_nullable_to_non_nullable
                    as String,
        targetPrice:
            freezed == targetPrice
                ? _value.targetPrice
                : targetPrice // ignore: cast_nullable_to_non_nullable
                    as double?,
        actualPrice:
            freezed == actualPrice
                ? _value.actualPrice
                : actualPrice // ignore: cast_nullable_to_non_nullable
                    as double?,
        targetPriceText:
            freezed == targetPriceText
                ? _value.targetPriceText
                : targetPriceText // ignore: cast_nullable_to_non_nullable
                    as String?,
        actualPriceText:
            freezed == actualPriceText
                ? _value.actualPriceText
                : actualPriceText // ignore: cast_nullable_to_non_nullable
                    as String?,
        currency:
            null == currency
                ? _value.currency
                : currency // ignore: cast_nullable_to_non_nullable
                    as String,
        memo:
            freezed == memo
                ? _value.memo
                : memo // ignore: cast_nullable_to_non_nullable
                    as String?,
        imageUrl:
            freezed == imageUrl
                ? _value.imageUrl
                : imageUrl // ignore: cast_nullable_to_non_nullable
                    as String?,
        isPurchased:
            null == isPurchased
                ? _value.isPurchased
                : isPurchased // ignore: cast_nullable_to_non_nullable
                    as bool,
        createdBy:
            null == createdBy
                ? _value.createdBy
                : createdBy // ignore: cast_nullable_to_non_nullable
                    as String,
        createdAt:
            null == createdAt
                ? _value.createdAt
                : createdAt // ignore: cast_nullable_to_non_nullable
                    as String,
        updatedAt:
            null == updatedAt
                ? _value.updatedAt
                : updatedAt // ignore: cast_nullable_to_non_nullable
                    as String,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$ShoppingItemImpl implements _ShoppingItem {
  const _$ShoppingItemImpl({
    required this.id,
    required this.tripId,
    required this.name,
    this.category = 'etc',
    this.targetPrice,
    this.actualPrice,
    this.targetPriceText,
    this.actualPriceText,
    this.currency = 'JPY',
    this.memo,
    this.imageUrl,
    this.isPurchased = false,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  factory _$ShoppingItemImpl.fromJson(Map<String, dynamic> json) =>
      _$$ShoppingItemImplFromJson(json);

  @override
  final String id;
  @override
  final String tripId;
  @override
  final String name;
  @override
  @JsonKey()
  final String category;
  @override
  final double? targetPrice;
  @override
  final double? actualPrice;
  @override
  final String? targetPriceText;
  @override
  final String? actualPriceText;
  @override
  @JsonKey()
  final String currency;
  @override
  final String? memo;
  @override
  final String? imageUrl;
  @override
  @JsonKey()
  final bool isPurchased;
  @override
  final String createdBy;
  @override
  final String createdAt;
  @override
  final String updatedAt;

  @override
  String toString() {
    return 'ShoppingItem(id: $id, tripId: $tripId, name: $name, category: $category, targetPrice: $targetPrice, actualPrice: $actualPrice, targetPriceText: $targetPriceText, actualPriceText: $actualPriceText, currency: $currency, memo: $memo, imageUrl: $imageUrl, isPurchased: $isPurchased, createdBy: $createdBy, createdAt: $createdAt, updatedAt: $updatedAt)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$ShoppingItemImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.category, category) ||
                other.category == category) &&
            (identical(other.targetPrice, targetPrice) ||
                other.targetPrice == targetPrice) &&
            (identical(other.actualPrice, actualPrice) ||
                other.actualPrice == actualPrice) &&
            (identical(other.targetPriceText, targetPriceText) ||
                other.targetPriceText == targetPriceText) &&
            (identical(other.actualPriceText, actualPriceText) ||
                other.actualPriceText == actualPriceText) &&
            (identical(other.currency, currency) ||
                other.currency == currency) &&
            (identical(other.memo, memo) || other.memo == memo) &&
            (identical(other.imageUrl, imageUrl) ||
                other.imageUrl == imageUrl) &&
            (identical(other.isPurchased, isPurchased) ||
                other.isPurchased == isPurchased) &&
            (identical(other.createdBy, createdBy) ||
                other.createdBy == createdBy) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt) &&
            (identical(other.updatedAt, updatedAt) ||
                other.updatedAt == updatedAt));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(
    runtimeType,
    id,
    tripId,
    name,
    category,
    targetPrice,
    actualPrice,
    targetPriceText,
    actualPriceText,
    currency,
    memo,
    imageUrl,
    isPurchased,
    createdBy,
    createdAt,
    updatedAt,
  );

  /// Create a copy of ShoppingItem
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$ShoppingItemImplCopyWith<_$ShoppingItemImpl> get copyWith =>
      __$$ShoppingItemImplCopyWithImpl<_$ShoppingItemImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$ShoppingItemImplToJson(this);
  }
}

abstract class _ShoppingItem implements ShoppingItem {
  const factory _ShoppingItem({
    required final String id,
    required final String tripId,
    required final String name,
    final String category,
    final double? targetPrice,
    final double? actualPrice,
    final String? targetPriceText,
    final String? actualPriceText,
    final String currency,
    final String? memo,
    final String? imageUrl,
    final bool isPurchased,
    required final String createdBy,
    required final String createdAt,
    required final String updatedAt,
  }) = _$ShoppingItemImpl;

  factory _ShoppingItem.fromJson(Map<String, dynamic> json) =
      _$ShoppingItemImpl.fromJson;

  @override
  String get id;
  @override
  String get tripId;
  @override
  String get name;
  @override
  String get category;
  @override
  double? get targetPrice;
  @override
  double? get actualPrice;
  @override
  String? get targetPriceText;
  @override
  String? get actualPriceText;
  @override
  String get currency;
  @override
  String? get memo;
  @override
  String? get imageUrl;
  @override
  bool get isPurchased;
  @override
  String get createdBy;
  @override
  String get createdAt;
  @override
  String get updatedAt;

  /// Create a copy of ShoppingItem
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$ShoppingItemImplCopyWith<_$ShoppingItemImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

NotificationItem _$NotificationItemFromJson(Map<String, dynamic> json) {
  return _NotificationItem.fromJson(json);
}

/// @nodoc
mixin _$NotificationItem {
  String get id => throw _privateConstructorUsedError;
  String? get tripId => throw _privateConstructorUsedError;
  String get userId => throw _privateConstructorUsedError;
  String get type => throw _privateConstructorUsedError;
  String get title => throw _privateConstructorUsedError;
  String get body => throw _privateConstructorUsedError;
  String? get url => throw _privateConstructorUsedError;
  String get dedupeKey => throw _privateConstructorUsedError;
  bool get isRead => throw _privateConstructorUsedError;
  String get createdAt => throw _privateConstructorUsedError;

  /// Serializes this NotificationItem to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of NotificationItem
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $NotificationItemCopyWith<NotificationItem> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $NotificationItemCopyWith<$Res> {
  factory $NotificationItemCopyWith(
    NotificationItem value,
    $Res Function(NotificationItem) then,
  ) = _$NotificationItemCopyWithImpl<$Res, NotificationItem>;
  @useResult
  $Res call({
    String id,
    String? tripId,
    String userId,
    String type,
    String title,
    String body,
    String? url,
    String dedupeKey,
    bool isRead,
    String createdAt,
  });
}

/// @nodoc
class _$NotificationItemCopyWithImpl<$Res, $Val extends NotificationItem>
    implements $NotificationItemCopyWith<$Res> {
  _$NotificationItemCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of NotificationItem
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = freezed,
    Object? userId = null,
    Object? type = null,
    Object? title = null,
    Object? body = null,
    Object? url = freezed,
    Object? dedupeKey = null,
    Object? isRead = null,
    Object? createdAt = null,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            tripId:
                freezed == tripId
                    ? _value.tripId
                    : tripId // ignore: cast_nullable_to_non_nullable
                        as String?,
            userId:
                null == userId
                    ? _value.userId
                    : userId // ignore: cast_nullable_to_non_nullable
                        as String,
            type:
                null == type
                    ? _value.type
                    : type // ignore: cast_nullable_to_non_nullable
                        as String,
            title:
                null == title
                    ? _value.title
                    : title // ignore: cast_nullable_to_non_nullable
                        as String,
            body:
                null == body
                    ? _value.body
                    : body // ignore: cast_nullable_to_non_nullable
                        as String,
            url:
                freezed == url
                    ? _value.url
                    : url // ignore: cast_nullable_to_non_nullable
                        as String?,
            dedupeKey:
                null == dedupeKey
                    ? _value.dedupeKey
                    : dedupeKey // ignore: cast_nullable_to_non_nullable
                        as String,
            isRead:
                null == isRead
                    ? _value.isRead
                    : isRead // ignore: cast_nullable_to_non_nullable
                        as bool,
            createdAt:
                null == createdAt
                    ? _value.createdAt
                    : createdAt // ignore: cast_nullable_to_non_nullable
                        as String,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$NotificationItemImplCopyWith<$Res>
    implements $NotificationItemCopyWith<$Res> {
  factory _$$NotificationItemImplCopyWith(
    _$NotificationItemImpl value,
    $Res Function(_$NotificationItemImpl) then,
  ) = __$$NotificationItemImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String? tripId,
    String userId,
    String type,
    String title,
    String body,
    String? url,
    String dedupeKey,
    bool isRead,
    String createdAt,
  });
}

/// @nodoc
class __$$NotificationItemImplCopyWithImpl<$Res>
    extends _$NotificationItemCopyWithImpl<$Res, _$NotificationItemImpl>
    implements _$$NotificationItemImplCopyWith<$Res> {
  __$$NotificationItemImplCopyWithImpl(
    _$NotificationItemImpl _value,
    $Res Function(_$NotificationItemImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of NotificationItem
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = freezed,
    Object? userId = null,
    Object? type = null,
    Object? title = null,
    Object? body = null,
    Object? url = freezed,
    Object? dedupeKey = null,
    Object? isRead = null,
    Object? createdAt = null,
  }) {
    return _then(
      _$NotificationItemImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        tripId:
            freezed == tripId
                ? _value.tripId
                : tripId // ignore: cast_nullable_to_non_nullable
                    as String?,
        userId:
            null == userId
                ? _value.userId
                : userId // ignore: cast_nullable_to_non_nullable
                    as String,
        type:
            null == type
                ? _value.type
                : type // ignore: cast_nullable_to_non_nullable
                    as String,
        title:
            null == title
                ? _value.title
                : title // ignore: cast_nullable_to_non_nullable
                    as String,
        body:
            null == body
                ? _value.body
                : body // ignore: cast_nullable_to_non_nullable
                    as String,
        url:
            freezed == url
                ? _value.url
                : url // ignore: cast_nullable_to_non_nullable
                    as String?,
        dedupeKey:
            null == dedupeKey
                ? _value.dedupeKey
                : dedupeKey // ignore: cast_nullable_to_non_nullable
                    as String,
        isRead:
            null == isRead
                ? _value.isRead
                : isRead // ignore: cast_nullable_to_non_nullable
                    as bool,
        createdAt:
            null == createdAt
                ? _value.createdAt
                : createdAt // ignore: cast_nullable_to_non_nullable
                    as String,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$NotificationItemImpl implements _NotificationItem {
  const _$NotificationItemImpl({
    required this.id,
    this.tripId,
    required this.userId,
    this.type = 'general',
    required this.title,
    this.body = '',
    this.url,
    required this.dedupeKey,
    this.isRead = false,
    required this.createdAt,
  });

  factory _$NotificationItemImpl.fromJson(Map<String, dynamic> json) =>
      _$$NotificationItemImplFromJson(json);

  @override
  final String id;
  @override
  final String? tripId;
  @override
  final String userId;
  @override
  @JsonKey()
  final String type;
  @override
  final String title;
  @override
  @JsonKey()
  final String body;
  @override
  final String? url;
  @override
  final String dedupeKey;
  @override
  @JsonKey()
  final bool isRead;
  @override
  final String createdAt;

  @override
  String toString() {
    return 'NotificationItem(id: $id, tripId: $tripId, userId: $userId, type: $type, title: $title, body: $body, url: $url, dedupeKey: $dedupeKey, isRead: $isRead, createdAt: $createdAt)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$NotificationItemImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.userId, userId) || other.userId == userId) &&
            (identical(other.type, type) || other.type == type) &&
            (identical(other.title, title) || other.title == title) &&
            (identical(other.body, body) || other.body == body) &&
            (identical(other.url, url) || other.url == url) &&
            (identical(other.dedupeKey, dedupeKey) ||
                other.dedupeKey == dedupeKey) &&
            (identical(other.isRead, isRead) || other.isRead == isRead) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(
    runtimeType,
    id,
    tripId,
    userId,
    type,
    title,
    body,
    url,
    dedupeKey,
    isRead,
    createdAt,
  );

  /// Create a copy of NotificationItem
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$NotificationItemImplCopyWith<_$NotificationItemImpl> get copyWith =>
      __$$NotificationItemImplCopyWithImpl<_$NotificationItemImpl>(
        this,
        _$identity,
      );

  @override
  Map<String, dynamic> toJson() {
    return _$$NotificationItemImplToJson(this);
  }
}

abstract class _NotificationItem implements NotificationItem {
  const factory _NotificationItem({
    required final String id,
    final String? tripId,
    required final String userId,
    final String type,
    required final String title,
    final String body,
    final String? url,
    required final String dedupeKey,
    final bool isRead,
    required final String createdAt,
  }) = _$NotificationItemImpl;

  factory _NotificationItem.fromJson(Map<String, dynamic> json) =
      _$NotificationItemImpl.fromJson;

  @override
  String get id;
  @override
  String? get tripId;
  @override
  String get userId;
  @override
  String get type;
  @override
  String get title;
  @override
  String get body;
  @override
  String? get url;
  @override
  String get dedupeKey;
  @override
  bool get isRead;
  @override
  String get createdAt;

  /// Create a copy of NotificationItem
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$NotificationItemImplCopyWith<_$NotificationItemImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

UserProfile _$UserProfileFromJson(Map<String, dynamic> json) {
  return _UserProfile.fromJson(json);
}

/// @nodoc
mixin _$UserProfile {
  String get id => throw _privateConstructorUsedError;
  String get email => throw _privateConstructorUsedError;
  String? get name => throw _privateConstructorUsedError;
  String? get avatarUrl => throw _privateConstructorUsedError;
  String get createdAt => throw _privateConstructorUsedError;
  String get baseCurrency => throw _privateConstructorUsedError;

  /// Serializes this UserProfile to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of UserProfile
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $UserProfileCopyWith<UserProfile> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $UserProfileCopyWith<$Res> {
  factory $UserProfileCopyWith(
    UserProfile value,
    $Res Function(UserProfile) then,
  ) = _$UserProfileCopyWithImpl<$Res, UserProfile>;
  @useResult
  $Res call({
    String id,
    String email,
    String? name,
    String? avatarUrl,
    String createdAt,
    String baseCurrency,
  });
}

/// @nodoc
class _$UserProfileCopyWithImpl<$Res, $Val extends UserProfile>
    implements $UserProfileCopyWith<$Res> {
  _$UserProfileCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of UserProfile
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? email = null,
    Object? name = freezed,
    Object? avatarUrl = freezed,
    Object? createdAt = null,
    Object? baseCurrency = null,
  }) {
    return _then(
      _value.copyWith(
            id:
                null == id
                    ? _value.id
                    : id // ignore: cast_nullable_to_non_nullable
                        as String,
            email:
                null == email
                    ? _value.email
                    : email // ignore: cast_nullable_to_non_nullable
                        as String,
            name:
                freezed == name
                    ? _value.name
                    : name // ignore: cast_nullable_to_non_nullable
                        as String?,
            avatarUrl:
                freezed == avatarUrl
                    ? _value.avatarUrl
                    : avatarUrl // ignore: cast_nullable_to_non_nullable
                        as String?,
            createdAt:
                null == createdAt
                    ? _value.createdAt
                    : createdAt // ignore: cast_nullable_to_non_nullable
                        as String,
            baseCurrency:
                null == baseCurrency
                    ? _value.baseCurrency
                    : baseCurrency // ignore: cast_nullable_to_non_nullable
                        as String,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$UserProfileImplCopyWith<$Res>
    implements $UserProfileCopyWith<$Res> {
  factory _$$UserProfileImplCopyWith(
    _$UserProfileImpl value,
    $Res Function(_$UserProfileImpl) then,
  ) = __$$UserProfileImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String id,
    String email,
    String? name,
    String? avatarUrl,
    String createdAt,
    String baseCurrency,
  });
}

/// @nodoc
class __$$UserProfileImplCopyWithImpl<$Res>
    extends _$UserProfileCopyWithImpl<$Res, _$UserProfileImpl>
    implements _$$UserProfileImplCopyWith<$Res> {
  __$$UserProfileImplCopyWithImpl(
    _$UserProfileImpl _value,
    $Res Function(_$UserProfileImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of UserProfile
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? email = null,
    Object? name = freezed,
    Object? avatarUrl = freezed,
    Object? createdAt = null,
    Object? baseCurrency = null,
  }) {
    return _then(
      _$UserProfileImpl(
        id:
            null == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                    as String,
        email:
            null == email
                ? _value.email
                : email // ignore: cast_nullable_to_non_nullable
                    as String,
        name:
            freezed == name
                ? _value.name
                : name // ignore: cast_nullable_to_non_nullable
                    as String?,
        avatarUrl:
            freezed == avatarUrl
                ? _value.avatarUrl
                : avatarUrl // ignore: cast_nullable_to_non_nullable
                    as String?,
        createdAt:
            null == createdAt
                ? _value.createdAt
                : createdAt // ignore: cast_nullable_to_non_nullable
                    as String,
        baseCurrency:
            null == baseCurrency
                ? _value.baseCurrency
                : baseCurrency // ignore: cast_nullable_to_non_nullable
                    as String,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$UserProfileImpl implements _UserProfile {
  const _$UserProfileImpl({
    required this.id,
    required this.email,
    this.name,
    this.avatarUrl,
    required this.createdAt,
    this.baseCurrency = 'KRW',
  });

  factory _$UserProfileImpl.fromJson(Map<String, dynamic> json) =>
      _$$UserProfileImplFromJson(json);

  @override
  final String id;
  @override
  final String email;
  @override
  final String? name;
  @override
  final String? avatarUrl;
  @override
  final String createdAt;
  @override
  @JsonKey()
  final String baseCurrency;

  @override
  String toString() {
    return 'UserProfile(id: $id, email: $email, name: $name, avatarUrl: $avatarUrl, createdAt: $createdAt, baseCurrency: $baseCurrency)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$UserProfileImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.email, email) || other.email == email) &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.avatarUrl, avatarUrl) ||
                other.avatarUrl == avatarUrl) &&
            (identical(other.createdAt, createdAt) ||
                other.createdAt == createdAt) &&
            (identical(other.baseCurrency, baseCurrency) ||
                other.baseCurrency == baseCurrency));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hash(
    runtimeType,
    id,
    email,
    name,
    avatarUrl,
    createdAt,
    baseCurrency,
  );

  /// Create a copy of UserProfile
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$UserProfileImplCopyWith<_$UserProfileImpl> get copyWith =>
      __$$UserProfileImplCopyWithImpl<_$UserProfileImpl>(this, _$identity);

  @override
  Map<String, dynamic> toJson() {
    return _$$UserProfileImplToJson(this);
  }
}

abstract class _UserProfile implements UserProfile {
  const factory _UserProfile({
    required final String id,
    required final String email,
    final String? name,
    final String? avatarUrl,
    required final String createdAt,
    final String baseCurrency,
  }) = _$UserProfileImpl;

  factory _UserProfile.fromJson(Map<String, dynamic> json) =
      _$UserProfileImpl.fromJson;

  @override
  String get id;
  @override
  String get email;
  @override
  String? get name;
  @override
  String? get avatarUrl;
  @override
  String get createdAt;
  @override
  String get baseCurrency;

  /// Create a copy of UserProfile
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$UserProfileImplCopyWith<_$UserProfileImpl> get copyWith =>
      throw _privateConstructorUsedError;
}

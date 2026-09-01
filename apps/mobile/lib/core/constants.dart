const List<String> placeCategories = [
  "airport",
  "accommodation",
  "restaurant",
  "cafe",
  "landmark",
  "shopping",
  "transport",
  "etc",
];

enum PlaceCategory {
  airport,
  accommodation,
  restaurant,
  cafe,
  landmark,
  shopping,
  transport,
  etc;

  String get label {
    switch (this) {
      case PlaceCategory.airport:
        return "공항";
      case PlaceCategory.accommodation:
        return "숙소";
      case PlaceCategory.restaurant:
        return "음식점";
      case PlaceCategory.cafe:
        return "카페";
      case PlaceCategory.landmark:
        return "랜드마크";
      case PlaceCategory.shopping:
        return "쇼핑";
      case PlaceCategory.transport:
        return "교통";
      case PlaceCategory.etc:
        return "기타";
    }
  }

  static PlaceCategory fromString(String val) {
    return PlaceCategory.values.firstWhere(
      (e) => e.name == val,
      orElse: () => PlaceCategory.etc,
    );
  }
}

enum TravelMode {
  walking,
  transit,
  driving;

  String get label {
    switch (this) {
      case TravelMode.walking:
        return "도보";
      case TravelMode.transit:
        return "대중교통";
      case TravelMode.driving:
        return "자동차";
    }
  }
}

enum TripRole {
  owner,
  editor,
  viewer;

  String get label {
    switch (this) {
      case TripRole.owner:
        return "여행장";
      case TripRole.editor:
        return "메이트";
      case TripRole.viewer:
        return "게스트";
    }
  }

  static TripRole fromString(String val) {
    return TripRole.values.firstWhere(
      (e) => e.name == val,
      orElse: () => TripRole.viewer,
    );
  }
}

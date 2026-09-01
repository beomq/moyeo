import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/map/city_boundary_data.dart';

void main() {
  test('all supported cities have valid polygons containing their centers', () {
    expect(cityBoundaryDefinitions.keys.toSet(), _supportedCities);

    for (final entry in cityBoundaryDefinitions.entries) {
      final definition = entry.value;
      expect(
        definition.boundaryPoints.length,
        greaterThan(3),
        reason: '${entry.key} boundary must be a polygon',
      );
      expect(
        _contains(definition.boundaryPoints, definition.center),
        isTrue,
        reason: '${entry.key} center must remain inside its boundary',
      );
      for (final point in definition.boundaryPoints) {
        expect(point.latitude, inInclusiveRange(-90, 90));
        expect(point.longitude, inInclusiveRange(-180, 180));
      }
    }
  });
}

bool _contains(List<CityBoundaryPoint> ring, CityBoundaryPoint point) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final current = ring[i];
    final previous = ring[j];
    final intersects =
        ((current.latitude > point.latitude) !=
            (previous.latitude > point.latitude)) &&
        (point.longitude <
            (previous.longitude - current.longitude) *
                    (point.latitude - current.latitude) /
                    (previous.latitude - current.latitude) +
                current.longitude);
    if (intersects) inside = !inside;
  }
  return inside;
}

const _supportedCities = <String>{
  '서울',
  '제주',
  '부산',
  '도쿄',
  '오사카',
  '후쿠오카',
  '삿포로',
  '오키나와',
  '가고시마',
  '하와이',
  '뉴욕',
  '로스앤젤레스',
  '샌프란시스코',
  '다낭',
  '하노이',
  '호치민',
  '나트랑',
  '타이베이',
  '가오슝',
  '방콕',
  '치앙마이',
  '푸켓',
  '파리',
};

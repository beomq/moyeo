import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_share/visit_share_screen.dart';

import 'discovery_fixture.dart';

void main() {
  setUpAll(loadFonts);
  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    for (final surface in ['overview', 'share', 'selected']) {
      testWidgets('missing-geometry KR-only $surface $theme pixels', (
        tester,
      ) async {
        final h = Discovery()..cities = [city('KR', '서울')];
        final export = surface == 'share';
        final selected = surface == 'selected';
        await h.pump(
          tester,
          dark: dark,
          path: selected ? '/visits/country/KR' : '/visits/map',
          home:
              export
                  ? VisitShareScreen(
                    summary: h.summary,
                    destinations: [stop(h.cities.single)],
                  )
                  : null,
        );
        final canvas = keyed('country-visit-map-canvas');
        final painter =
            tester.widget<CustomPaint>(canvas).painter!
                as CountryVisitMapPainter;
        expect(painter.countryVisitCounts, {'KR': 1});
        expect(painter.selectedCountryIso2, selected ? 'KR' : isNull);
        final origin = tester.getTopLeft(
          export ? keyed('visit-share-export-aspect-ratio') : frame,
        );
        final map = tester.getRect(canvas).shift(-origin);
        final png = await capture(
          tester,
          'KR-only-$surface-$theme',
          export: export,
        );
        final pixels = (await tester.runAsync(() => _decode(png)))!;
        final pixelsWidth = ByteData.sublistView(png).getUint32(16);
        final primary = painter.colors.primary.toARGB32() & 0xffffff;
        int count(Rect region) {
          var hits = 0;
          for (
            var y = (region.top * 2).round();
            y < (region.bottom * 2).round();
            y++
          ) {
            for (
              var x = (region.left * 2).round();
              x < (region.right * 2).round();
              x++
            ) {
              if (pixels.getUint32(4 * (y * pixelsWidth + x)) >> 8 == primary) {
                hits++;
              }
            }
          }
          return hits;
        }

        if (selected) {
          // Only the genuine selected outline, not a translucent visit fill,
          // should produce a substantial solid primary stroke on this canvas.
          expect(count(map.deflate(2)), greaterThan(100));
          return;
        }
        final unnamed = painter.countries.where((c) => c.iso2 == null);
        expect(unnamed, hasLength(2));
        final hits = <String, int>{};
        for (final country in unnamed) {
          final points = country.polygons.expand((p) => p).expand((r) => r);
          final bounds = points
              .map((p) => Offset(p.longitude, -p.latitude) & Size.zero)
              .reduce((a, b) => a.expandToInclude(b));
          final center = map.center + bounds.center * (map.width / 360);
          hits[country.name] = count(
            Rect.fromCircle(center: center, radius: 6),
          );
        }
        expect(hits, {
          'Turkish Republic of Northern Cyprus': 0,
          'Somaliland': 0,
        });
      });
    }
  }
}

Future<ByteData> _decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

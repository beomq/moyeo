# P2-2: flutter_map Tile Caching & Marker Clustering Evaluation

## Scope
Evaluate `flutter_map` tile caching and marker clustering options for the moyeo/trip mobile app.

## Investigation Method
- Searched `apps/mobile/lib` and `apps/mobile/test` for imports or usages of `flutter_map`, `FlutterMap`, `TileLayer`, `MarkerLayer`, `Polygon`, `Polyline`, and `latlong2`.
- Searched `apps/mobile/lib/presentation` for any embedded map widget references (`GoogleMap`, `NaverMap`, `KakaoMap`, `Mapbox`, `FlutterMap`).
- Reviewed `apps/mobile/pubspec.yaml` dependencies.

## Findings

### 1. Map package declared but not used
`pubspec.yaml` already declares:

```yaml
# Map
flutter_map: ^7.0.2
latlong2: ^0.9.1
```

However, **no source file in `lib/` or `test/` imports or uses these packages**. The only map-related string found in `lib/presentation` is an external Google Maps search URL launcher in `trip_schedule_detail_screen.dart`:

```dart
final url = Uri.parse(
  'https://www.google.com/maps/search/?api=1&query=$query',
);
if (await canLaunchUrl(url)) {
  await launchUrl(url, mode: LaunchMode.externalApplication);
}
```

This opens the device browser/Google Maps app; it is not an embedded map widget.

### 2. No embedded map UI in `lib/presentation`
A directory scan of `lib/presentation` shows screens/tabs for trip list, dashboard, schedule, wishlist, shopping, expenses, photos, workspace, profile, and notifications. There is no map screen, map tab, or map widget.

### 3. Marketing copy is not implemented
The app-level "감성 지도" concept referenced in product materials is not backed by an actual map feature in the current Flutter presentation layer.

## Recommendation
Defer P2-2 until an embedded map feature is implemented. At that point, evaluate:

- **Tile caching**: use `flutter_map_cache` (backed by `dio_cache_interceptor`) or a custom `TileProvider` with `CachedNetworkImageProvider`/filesystem caching via `path_provider`. For offline-first trips, consider `mbtiles` or a pre-seeded tile cache.
- **Marker clustering**: add `flutter_map_markercluster` once a `MarkerLayer` with many pins is needed. It builds quad-tree clusters and is the standard companion plugin for `flutter_map`.
- **Provider choice**: default OSM tiles via `TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png')` are fine for evaluation, but production should pick a licensed provider (Mapbox, Kakao, Naver) to avoid OSM rate/TOS issues.

## Conclusion
No map widget is currently rendered anywhere in `lib/presentation`. P2-2 is not actionable today.

---
- Evaluation date: 2026-06-24
- Branch: `refactor/mobile-ui`

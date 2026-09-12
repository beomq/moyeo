# Visit map integration contract

Public export: `package:moyeo/presentation/visit_map/visit_map.dart`.

Routes are owned by the app router:

- `/visits/map` -> `PersonalVisitMapScreen`
- `/visits/country/:countryIso2` -> `CountryVisitDetailScreen(countryIso2: ...)`

Constructor contracts:

```dart
PersonalVisitMapScreen({
  Key? key,
  ValueChanged<String>? onOpenCountry,
  VoidCallback? onOpenHistory,
  VoidCallback? onAddVisit,
  VoidCallback? onShare,
})

CountryVisitDetailScreen({
  Key? key,
  required String countryIso2,
  ValueChanged<String>? onOpenJourney,
  VoidCallback? onOpenHistory,
})
```

Recommended route callbacks:

- `onOpenCountry`: `/visits/country/${Uri.encodeComponent(iso2)}`
- `onOpenHistory` and country detail `onOpenHistory`: `/visits`
- `onAddVisit`: `/visits/new`
- `onOpenJourney`: `/visits/edit/${Uri.encodeComponent(journeyId)}`
- `onShare`: `/visits/share`

`CountryVisitMap` and immutable `VisitMapMarker` are reusable by the share
preview. City markers remain off unless `showCityMarkers: true` is explicitly
passed.

Production repository dependencies resolve through
`personalVisitRepositoryProvider`, `destinationProvider`, and
`worldGeometryRepositoryProvider`. Parent DI must register one singleton:

```dart
sl.registerLazySingleton<WorldGeometryRepository>(
  WorldGeometryRepository.new,
);
```

The parent must register this Flutter asset:

```yaml
flutter:
  assets:
    - assets/data/world_countries.geojson
```

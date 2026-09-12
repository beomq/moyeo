# Global trip presentation integration

Public import:

```dart
import 'package:moyeo/presentation/global_trip/global_trip.dart';
```

## Destination picker

Push `GlobalCityPickerScreen` and await `List<GlobalDestinationSelection>?`.
The list preserves selection order. `null` means caller cancellation; do not turn
it into an empty selection. Set `allowMultiple: false` for a one-stop chooser.
Country-only and unresolved/manual results have `city == null`; use
`isCountryOnly` and `isUnresolved` to distinguish them. Personal history can
reuse the same screen with country-only plus optional catalog cities.

```dart
final selected = await Navigator.push<List<GlobalDestinationSelection>>(
  context,
  MaterialPageRoute(builder: (_) => const GlobalCityPickerScreen()),
);
```

## Trip creation

Push `GlobalTripCreateScreen` to receive the created trip ID, or provide
`onCreated`. The legacy whole-trip start/end dates remain mandatory and are
always supplied by the user. Stop-level dates remain null until explicitly
edited. If stop creation partially fails, the screen retains `createdTripId`,
completed-stop progress, and pending destination identity; retry resumes without
creating a second trip and completion is not reported early.

`AddTripDialog` is the existing trip-list adapter. It presents this screen,
refreshes the trip list after success, closes the dialog, and keeps the existing
workspace navigation behavior. Invite UI is untouched.

## Route editor

Construct `TripRouteEditorScreen(tripId: id)`. It loads ordered stops, supports
repeated destinations, nullable local dates, IANA time zones, add/edit/delete,
and sends the complete ID order through the atomic reorder RPC. Date overlaps
produce an explanatory warning and remain valid.

## Host wiring and tests

The parent feature owns router/DI registration. Repository-backed behavior is
the default through `globalTripGatewayProvider`; widget tests can override that
provider with a `GlobalTripGateway` fake. No screen calls Supabase directly.

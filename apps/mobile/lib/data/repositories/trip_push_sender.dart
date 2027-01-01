import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Lets the server send what it has just written down for the others of a trip.
///
/// Never awaited and never failing: the notices are already in their lists, and
/// whatever did not go out now goes with the next call for the same trip.
void sendTripPushes(SupabaseClient client, String tripId) {
  unawaited(
    Future.sync(
      () => client.functions.invoke('send-push', body: {'tripId': tripId}),
    ).then<void>(
      (_) {},
      onError: (Object _) => debugPrint('Trip pushes were not sent'),
    ),
  );
}

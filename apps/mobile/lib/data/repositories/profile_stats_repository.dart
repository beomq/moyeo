import 'package:moyeo/core/util/money_minor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef ProfileCompanion = ({String id, String name, String? avatarUrl});
typedef ProfileBurden = ({String title, double amount});
typedef ProfileTrip = ({
  String id,
  String title,
  String? city,
  String currency,
  List<ProfileBurden> spending,
  List<ProfileCompanion> companions,
});
typedef ProfileProjection = ({String baseCurrency, List<ProfileTrip> trips});

abstract interface class MyPageStatsRepository {
  /// Null means the request was superseded, never a partial result.
  Future<ProfileProjection?> load(String viewer, bool Function() isCurrent);
}

class ProfileStatsRepository implements MyPageStatsRepository {
  const ProfileStatsRepository(this._client, this._loadBaseCurrency);

  final SupabaseClient _client;
  final Future<String> Function(String) _loadBaseCurrency;
  static const _limit = 50;

  @override
  Future<ProfileProjection?> load(String viewer, bool Function() isCurrent) async {
    final base = (await _loadBaseCurrency(viewer)).trim().toUpperCase();
    if (!isCurrent()) return null;
    if (!_currency.hasMatch(base)) throw const FormatException('Invalid currency');
    final trips = <ProfileTrip>[];
    String? cursor;
    do {
      final data = await _client.rpc<Object?>(
        'my_travel_stats_page',
        params: {'p_after_trip_id': cursor, 'p_limit': _limit},
      );
      if (!isCurrent()) return null;
      if (data case {'viewer_id': String id, 'rows': List rows, 'next': final next}
          when id == viewer && rows.length <= _limit) {
        if (cursor != null && rows.isEmpty) {
          throw const FormatException('Missing continuation');
        }
        for (final row in rows) {
          final trip = _trip(row, viewer);
          if (cursor != null && trip.id.compareTo(cursor) <= 0) {
            throw const FormatException('Invalid trip order');
          }
          trips.add(trip);
          cursor = trip.id;
        }
        if (next == null) break;
        if (rows.length != _limit || next != cursor) {
          throw const FormatException('Invalid cursor');
        }
      } else {
        throw const FormatException('Invalid profile page');
      }
    } while (true);
    return (baseCurrency: base, trips: trips);
  }
}

final _currency = RegExp(r'^[A-Z]{3}$');
final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

ProfileTrip _trip(Object? row, String viewer) {
  if (row case {
    'id': String id, 'title': String title, 'city': String? city,
    'base_currency': String currency, 'exponent': int exponent,
    'spending': List spending, 'companions': List companions,
  } when _uuid.hasMatch(id) && _currency.hasMatch(currency) &&
      exponent >= 0 && exponent <= 4) {
    final people = <ProfileCompanion>[];
    final seen = {viewer};
    for (final person in companions) {
      if (person case {
        'id': String user, 'name': String? name, 'avatar_url': String? avatar,
      } when _uuid.hasMatch(user) && seen.add(user)) {
        people.add((id: user, name: name ?? '여행 멤버', avatarUrl: avatar));
      } else {
        throw const FormatException('Invalid companion');
      }
    }
    return (
      id: id, title: title, city: city?.trim(), currency: currency,
      companions: people,
      spending: [for (final item in spending) ..._burdens(item, exponent)],
    );
  }
  throw const FormatException('Invalid profile trip');
}

Iterable<ProfileBurden> _burdens(Object? item, int exponent) sync* {
  if (item case {
    'title': String title, 'amount_minor': String raw, 'legacy_amount': String? legacy,
  } when RegExp(r'^\d{1,19}$').hasMatch(raw) &&
      (legacy == null || RegExp(r'^\d+(\.\d+)?$').hasMatch(legacy))) {
    final minor = BigInt.parse(raw);
    final previous = legacy == null ? 0.0 : double.parse(legacy);
    if (minor.bitLength <= 63 && previous.isFinite) {
      // Let the decimal accumulator combine these before converting to won.
      final amount = double.parse(MoneyMinor.format(minor, exponent: exponent));
      yield (title: title, amount: amount);
      if (previous != 0) yield (title: title, amount: previous);
      return;
    }
  }
  throw const FormatException('Invalid personal burden');
}

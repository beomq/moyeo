import 'package:supabase_flutter/supabase_flutter.dart';

/// What one person wants on his phone. The list in the app keeps everything.
class NotificationSettings {
  const NotificationSettings({
    this.enabled = true,
    this.memberJoin = true,
    this.moneyRequest = true,
  });

  final bool enabled;
  final bool memberJoin;
  final bool moneyRequest;

  NotificationSettings copyWith({
    bool? enabled,
    bool? memberJoin,
    bool? moneyRequest,
  }) => NotificationSettings(
    enabled: enabled ?? this.enabled,
    memberJoin: memberJoin ?? this.memberJoin,
    moneyRequest: moneyRequest ?? this.moneyRequest,
  );
}

class NotificationSettingsRepository {
  NotificationSettingsRepository(this._client);

  final SupabaseClient _client;
  static const _limit = Duration(seconds: 15);

  /// Somebody who never changed anything has no row and gets everything.
  Future<NotificationSettings> read(String user) async {
    final row = await _client
        .from('notification_settings')
        .select('push_enabled,member_join,money_request')
        .eq('user_id', user)
        .maybeSingle()
        .timeout(_limit);
    if (row == null) return const NotificationSettings();
    return NotificationSettings(
      enabled: row['push_enabled'] as bool,
      memberJoin: row['member_join'] as bool,
      moneyRequest: row['money_request'] as bool,
    );
  }

  Future<void> save(String user, NotificationSettings settings) => _client
      .from('notification_settings')
      .upsert({
        'user_id': user,
        'push_enabled': settings.enabled,
        'member_join': settings.memberJoin,
        'money_request': settings.moneyRequest,
      })
      .timeout(_limit);
}

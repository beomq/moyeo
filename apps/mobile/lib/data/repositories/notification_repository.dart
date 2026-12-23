import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/trip_models.dart';

class NotificationRepository {
  NotificationRepository(this._client);

  final SupabaseClient _client;
  static const pageSize = 100;

  Future<int> unread(String user) =>
      _client.from('notifications').count().eq('user_id', user).eq('is_read', false);

  Future<List<NotificationItem>> page(String user, NotificationItem? after) async {
    var query = _client.from('notifications').select(
      'id,tripId:trip_id,userId:user_id,type,title,body,url,'
      'dedupeKey:dedupe_key,isRead:is_read,createdAt:created_at',
    ).eq('user_id', user);
    if (after != null) {
      final time = DateTime.parse(after.createdAt).toUtc().toIso8601String();
      query = query.or(
        'created_at.lt.$time,and(created_at.eq.$time,id.lt.${after.id})',
      );
    }
    final rows = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(pageSize);
    return rows.map(NotificationItem.fromJson).toList();
  }

  Future<void> change(String user, String id, {required bool delete}) async {
    final table = _client.from('notifications');
    final mutation = delete ? table.delete() : table.update({'is_read': true});
    final affected = await mutation
        .eq('user_id', user)
        .eq('id', id)
        .select('id')
        .single();
    if (affected['id'] != id) throw StateError('알림 변경 실패');
  }
}

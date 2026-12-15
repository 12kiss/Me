import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';

class ReadStatusService {
  static String _key(String userId, String conversationId) =>
      'last_read_${userId}_$conversationId';

  static Future<DateTime?> getLastRead(
    String userId,
    String conversationId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(userId, conversationId));
    final local = raw == null || raw.isEmpty
        ? null
        : DateTime.tryParse(raw)?.toUtc();
    try {
      final row = await supabase
          .from('conversation_reads')
          .select('last_read_at')
          .eq('conversation_id', conversationId)
          .eq('user_id', userId)
          .maybeSingle();
      final remote = DateTime.tryParse(row?['last_read_at']?.toString() ?? '')
          ?.toUtc();
      final latest = _latest(local, remote);
      if (latest != null && (local == null || latest.isAfter(local))) {
        await prefs.setString(
          _key(userId, conversationId),
          latest.toIso8601String(),
        );
      }
      return latest;
    } catch (_) {
      return local;
    }
  }

  static Future<void> markAsRead(
    String userId,
    String conversationId, {
    DateTime? timestamp,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final next = (timestamp ?? DateTime.now()).toUtc();
    final key = _key(userId, conversationId);
    final currentRaw = prefs.getString(key);
    final current = currentRaw == null
        ? null
        : DateTime.tryParse(currentRaw)?.toUtc();
    // Persist locally first so the badge remains correct during a network outage.
    final latest = _latest(current, next)!;
    await prefs.setString(key, latest.toIso8601String());
    try {
      await supabase.rpc(
        'mark_conversation_read',
        params: {
          'p_conversation_id': conversationId,
          'p_last_read_at': latest.toIso8601String(),
        },
      );
    } catch (_) {
      // The local cursor remains available and will be reconciled next time.
    }
  }

  static DateTime? _latest(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }
}

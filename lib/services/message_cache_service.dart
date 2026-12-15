import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Small, per-account cache of the most recent messages in each conversation.
/// It is a convenience for offline reading, not encrypted storage or a sync queue.
class MessageCacheService {
  static const _maxMessages = 250;

  static String _key(String userId, String conversationId) =>
      'colombe_messages_${userId}_$conversationId';

  static Future<List<Map<String, dynamic>>> load({
    required String userId,
    required String conversationId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(userId, conversationId));
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .where((row) => row['id'] != null && row['created_at'] != null)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save({
    required String userId,
    required String conversationId,
    required List<Map<String, dynamic>> messages,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final recent = messages.length <= _maxMessages
          ? messages
          : messages.sublist(messages.length - _maxMessages);
      await prefs.setString(_key(userId, conversationId), jsonEncode(recent));
    } catch (_) {
      // A local storage failure must not interrupt live message delivery.
    }
  }
}

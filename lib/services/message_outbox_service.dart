import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

class PendingMessage {
  final String clientMessageId;
  final String conversationId;
  final String senderId;
  final String body;
  final DateTime createdAt;
  final String? replyTo;

  const PendingMessage({
    required this.clientMessageId,
    required this.conversationId,
    required this.senderId,
    required this.body,
    required this.createdAt,
    this.replyTo,
  });

  factory PendingMessage.fromMap(Map<String, dynamic> value) => PendingMessage(
    clientMessageId: value['client_message_id'] as String,
    conversationId: value['conversation_id'] as String,
    senderId: value['sender_id'] as String,
    body: value['body'] as String,
    createdAt: DateTime.parse(value['created_at'] as String).toUtc(),
    replyTo: value['reply_to'] as String?,
  );

  Map<String, String?> toMap() => {
    'client_message_id': clientMessageId,
    'conversation_id': conversationId,
    'sender_id': senderId,
    'body': body,
    'created_at': createdAt.toUtc().toIso8601String(),
    'reply_to': replyTo,
  };

  Map<String, dynamic> toMessageRow({String deliveryState = 'pending'}) => {
    'id': 'local_$clientMessageId',
    'client_message_id': clientMessageId,
    'conversation_id': conversationId,
    'sender_id': senderId,
    'body': body,
    'created_at': createdAt.toUtc().toIso8601String(),
    'delivery_state': deliveryState,
    'reply_to': replyTo,
  };
}

/// Durable local outbox. Server delivery uses clientMessageId for idempotency.
class MessageOutboxService {
  static String _key(String userId, String conversationId) =>
      'colombe_outbox_${userId}_$conversationId';

  static String newClientMessageId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static Future<List<PendingMessage>> list({
    required String userId,
    required String conversationId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(userId, conversationId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final values = jsonDecode(raw);
      if (values is! List) return const [];
      return values
          .whereType<Map>()
          .map(
            (value) => PendingMessage.fromMap(Map<String, dynamic>.from(value)),
          )
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static Future<void> enqueue(PendingMessage message) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(message.senderId, message.conversationId);
    final pending = await list(
      userId: message.senderId,
      conversationId: message.conversationId,
    );
    if (pending.any(
      (item) => item.clientMessageId == message.clientMessageId,
    )) {
      return;
    }
    final saved = await prefs.setString(
      key,
      jsonEncode([...pending, message].map((item) => item.toMap()).toList()),
    );
    if (!saved) {
      throw StateError('Le message ne peut pas être conservé hors connexion.');
    }
  }

  static Future<void> remove(PendingMessage message) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(message.senderId, message.conversationId);
    final pending = await list(
      userId: message.senderId,
      conversationId: message.conversationId,
    );
    final remaining = pending
        .where((item) => item.clientMessageId != message.clientMessageId)
        .map((item) => item.toMap())
        .toList();
    if (remaining.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, jsonEncode(remaining));
    }
  }
}

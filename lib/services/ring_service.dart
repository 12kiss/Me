import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Pourquoi le serveur n'a pas fait sonner l'autre téléphone.
enum RingProblem { offline, unavailable, tooMany }

/// Appels gardés une minute par le serveur, pour un téléphone fermé.
abstract final class RingService {
  /// Rend null si le serveur a bien pris l'appel.
  static Future<RingProblem?> ring({
    required String conversation,
    required String callId,
    required String target,
    required Map<String, dynamic> offer,
    bool group = false,
  }) async {
    try {
      await supabase.rpc(
        'colombe_ring',
        params: {
          'p_conversation': conversation,
          'p_call_id': callId,
          'p_target': target,
          'p_group': group,
          'p_offer': offer,
        },
      );
      return null;
    } on PostgrestException catch (error) {
      if (error.message.contains('recipient_unavailable')) {
        return RingProblem.unavailable;
      }
      return error.message.contains('too_many_calls')
          ? RingProblem.tooMany
          : RingProblem.offline;
    } catch (_) {
      // L'invitation directe reste possible si l'autre application est ouverte.
      return RingProblem.offline;
    }
  }

  /// Mon écran d'appel est affiché : l'appelant peut entendre que ça sonne.
  static Future<void> rang(String callId) async {
    try {
      await supabase.rpc('colombe_call_rang', params: {'p_call_id': callId});
    } catch (_) {
      // L'appel marche quand même, l'appelant ne voit juste pas « ça sonne ».
    }
  }

  /// Combien de téléphones sonnent, sur combien. Null si le réseau ne répond pas.
  static Future<({int total, int rang, int refused})?> progress(
    String callId,
  ) async {
    try {
      final row = await supabase
          .rpc('colombe_call_progress', params: {'p_call_id': callId})
          .timeout(const Duration(seconds: 6));
      if (row is! Map) return null;
      int number(String key) => (row[key] as num?)?.toInt() ?? 0;
      return (
        total: number('total'),
        rang: number('rang'),
        refused: number('refused'),
      );
    } catch (_) {
      return null;
    }
  }

  /// Réponse, refus ou raccrochage : plus aucun appareil ne sonne.
  static Future<void> done(String callId) async {
    try {
      await supabase.rpc('colombe_call_done', params: {'p_call_id': callId});
    } catch (_) {
      // L'appel expire seul après une minute.
    }
  }

  static Future<List<Map<String, dynamic>>> incoming() async => [
    for (final row in await supabase.rpc('colombe_incoming_calls') as List)
      Map<String, dynamic>.from(row as Map),
  ];
}

/// Envoie un signal d'appel. Il voyage dans « payload » : la bibliothèque écrit
/// son propre « type » autour, et remplacerait le nôtre.
Future<void> sendCallSignal(
  RealtimeChannel channel,
  Map<String, dynamic> signal,
) async {
  final sent = await channel.sendBroadcastMessage(
    event: 'signal',
    payload: callEnvelope({
      ...signal,
      'from_user_id': supabase.auth.currentUser?.id,
    }),
  );
  if (sent != ChannelResponse.ok) throw StateError('Signal non envoyé.');
}

Map<String, dynamic> callEnvelope(Map<String, dynamic> signal) => {
  'payload': signal,
};

/// Ouvre l'enveloppe d'un signal reçu.
Map<String, dynamic> callSignal(Map<String, dynamic> raw) {
  final inside = raw['payload'];
  return inside is Map ? Map<String, dynamic>.from(inside) : raw;
}

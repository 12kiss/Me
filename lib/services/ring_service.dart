import '../config/supabase_config.dart';

/// Appels gardés une minute par le serveur, pour un téléphone fermé.
abstract final class RingService {
  static Future<void> ring({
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
    } catch (_) {
      // L'invitation directe reste possible si l'autre application est ouverte.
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

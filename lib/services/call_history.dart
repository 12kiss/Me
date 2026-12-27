import 'package:flutter/foundation.dart';

import '../config/supabase_config.dart';

/// Un appel du journal : reçu, passé ou manqué.
typedef CallEntry = ({
  String conversation,
  String title,
  String? person,
  bool group,
  bool video,
  bool mine,
  String status,
  bool fresh,
  DateTime at,
});

/// Le journal des appels et les nombres de la barre du bas.
abstract final class CallHistory {
  static final entries = ValueNotifier<List<CallEntry>?>(null);
  static final missed = ValueNotifier(0);
  static final unreadMessages = ValueNotifier(0);

  static CallEntry read(Map<dynamic, dynamic> row) => (
    conversation: row['conversation'].toString(),
    title: row['title']?.toString() ?? 'Appel COLOMBE',
    person: row['person']?.toString(),
    group: row['group'] == true,
    video: row['video'] == true,
    mine: row['mine'] == true,
    status: row['status']?.toString() ?? 'missed',
    fresh: row['fresh'] == true,
    at: DateTime.parse(row['at'].toString()).toLocal(),
  );

  /// Les appels qui se suivent avec la même personne tiennent sur une ligne.
  static List<({CallEntry call, int times})> grouped(List<CallEntry> calls) {
    final rows = <({CallEntry call, int times})>[];
    for (final call in calls) {
      final last = rows.lastOrNull;
      if (last != null &&
          last.call.conversation == call.conversation &&
          last.call.mine == call.mine &&
          last.call.status == call.status &&
          last.call.at.day == call.at.day &&
          last.call.at.difference(call.at) < const Duration(days: 1)) {
        rows.last = (call: last.call, times: last.times + 1);
      } else {
        rows.add((call: call, times: 1));
      }
    }
    return rows;
  }

  static Future<void> count() async {
    if (supabase.auth.currentUser == null) return;
    try {
      missed.value = (await supabase.rpc('colombe_missed_calls') as num)
          .toInt();
    } catch (_) {
      // Hors connexion, on garde le dernier nombre.
    }
  }

  /// Relit le journal. Les appels manqués sont alors vus.
  static Future<void> load() async {
    try {
      entries.value = [
        for (final row in await supabase.rpc('colombe_call_history') as List)
          read(row as Map),
      ];
    } catch (_) {
      entries.value ??= const [];
    }
    await count();
  }

  static Future<void> seen() async {
    if (missed.value == 0) return;
    try {
      await supabase.rpc('colombe_calls_seen');
      missed.value = 0;
    } catch (_) {
      // Le nombre reste, il partira la prochaine fois.
    }
  }

  static Future<void> refused(String callId) async {
    try {
      await supabase.rpc('colombe_call_refused', params: {'p_call_id': callId});
    } catch (_) {
      // Sans réseau, l'appel reste « reçu ».
    }
  }
}

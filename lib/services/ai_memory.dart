import '../config/supabase_config.dart';

/// Une discussion gardée avec COLOMBE IA.
typedef AiChat = ({String id, String title, DateTime at});

/// Une phrase d'une ancienne discussion.
typedef AiLine = ({String text, bool mine, bool spoken});

/// « aujourd'hui », « hier », « il y a 3 jours ».
String sinceDay(DateTime at, DateTime now) {
  final day = at.toLocal();
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  return switch (days) {
    <= 0 => 'aujourd’hui',
    1 => 'hier',
    < 31 => 'il y a $days jours',
    < 61 => 'il y a un mois',
    _ => 'il y a ${days ~/ 30} mois',
  };
}

/// Ce que COLOMBE IA garde des échanges. Chacun ne voit et n'efface que les siens.
class AiMemory {
  static Future<List<AiChat>> chats({int limit = 60}) async => [
    for (final row
        in await supabase
            .from('ai_chats')
            .select('id, title, updated_at')
            .order('updated_at', ascending: false)
            .limit(limit))
      (
        id: row['id'].toString(),
        title: row['title'].toString(),
        at: DateTime.parse(row['updated_at'].toString()),
      ),
  ];

  /// Les derniers échanges d'une discussion, du plus ancien au plus récent.
  static Future<List<AiLine>> lines(String chat) async {
    final rows = await supabase
        .from('ai_messages')
        .select('id, role, body, spoken')
        .eq('chat_id', chat)
        .order('id', ascending: false)
        .limit(100);
    return [
      for (final row in rows.reversed)
        (
          text: row['body'].toString(),
          mine: row['role'] == 'user',
          spoken: row['spoken'] == true,
        ),
    ];
  }

  static Future<({bool on, String notes})> read() async {
    final row = await supabase
        .from('ai_memory')
        .select('enabled, notes')
        .maybeSingle();
    return (
      on: row?['enabled'] as bool? ?? true,
      notes: row?['notes']?.toString() ?? '',
    );
  }

  static Future<void> remember(bool on) =>
      supabase.rpc<void>('colombe_ai_remember', params: {'p_on': on});

  static Future<void> forget() => supabase.rpc<void>('colombe_ai_forget');

  static Future<void> remove(String chat) =>
      supabase.from('ai_chats').delete().eq('id', chat);

  /// Ce que COLOMBE a dit à voix haute, jamais la voix de la personne.
  static Future<void> keepVoice(String text) async {
    try {
      await supabase.rpc<void>(
        'colombe_ai_keep_voice',
        params: {'p_text': text},
      );
    } catch (_) {
      // Sans réseau, cette conversation ne sera pas retenue.
    }
  }
}

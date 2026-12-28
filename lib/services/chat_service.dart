import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'media_service.dart';
import 'message_outbox_service.dart';

class ChatService {
  /// Renvoie l'identifiant du message sur le serveur. Peut être rappelé sans créer de doublon.
  static Future<String> send(PendingMessage message) async {
    try {
      return (await supabase.rpc(
        'colombe_send_message',
        params: {
          'p_conversation_id': message.conversationId,
          'p_client_message_id': message.clientMessageId,
          'p_body': message.body,
          'p_reply_to': message.replyTo,
        },
      )).toString();
    } on PostgrestException catch (error) {
      // Base pas encore mise à jour : ancien envoi, sans la citation.
      if (error.code != 'PGRST202') rethrow;
      return (await supabase.rpc(
        'send_message_idempotent',
        params: {
          'p_conversation_id': message.conversationId,
          'p_client_message_id': message.clientMessageId,
          'p_body': message.body,
        },
      )).toString();
    }
  }

  /// Mes discussions, pour choisir où transférer un message.
  static Future<List<({String id, String title, bool group, String? person})>>
  mine(String me) async {
    final rows = await supabase
        .from('conversation_members')
        .select('conversation_id, conversations(id, kind, title)')
        .eq('user_id', me);
    final chats = [
      for (final row in rows)
        if (row['conversations'] case final Map c) c,
    ];
    if (chats.isEmpty) return const [];
    final others = await supabase
        .from('conversation_members')
        .select('conversation_id, user_id')
        .inFilter('conversation_id', [for (final c in chats) c['id']])
        .neq('user_id', me);
    final names = {
      for (final row
          in await supabase.from('profiles').select('id, display_name'))
        row['id'].toString(): row['display_name']?.toString() ?? '',
    };
    final personOf = {
      for (final row in others)
        row['conversation_id'].toString(): row['user_id'].toString(),
    };
    return [
      for (final c in chats)
        () {
          final id = c['id'].toString();
          final group = c['kind'] == 'group';
          final own = c['title']?.toString().trim() ?? '';
          final name = group ? '' : names[personOf[id]] ?? '';
          return (
            id: id,
            title: name.isNotEmpty
                ? name
                : own.isNotEmpty
                ? own
                : 'Discussion',
            group: group,
            person: group ? null : personOf[id],
          );
        }(),
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  static Future<void> sendPoll(
    String conversation,
    String question,
    List<String> options,
  ) => supabase.rpc(
    'colombe_send_poll',
    params: {
      'p_conversation_id': conversation,
      'p_client_message_id': MessageOutboxService.newClientMessageId(),
      'p_question': question,
      'p_options': options,
    },
  );

  static Future<void> sendGif(
    String conversation,
    String code,
    String label,
    String? replyTo,
  ) => supabase.rpc(
    'colombe_send_gif',
    params: {
      'p_conversation_id': conversation,
      'p_client_message_id': MessageOutboxService.newClientMessageId(),
      'p_code': code,
      'p_label': label,
      'p_reply_to': replyTo,
    },
  );

  static Future<void> vote(String id, int? choice) => supabase.rpc(
    'colombe_vote',
    params: {'p_message_id': id, 'p_choice': choice},
  );

  /// Les textes d'avant, du plus ancien au plus récent.
  static Future<List<({String body, DateTime at})>> history(
    String id,
  ) async => [
    for (final row in await supabase.rpc(
      'colombe_message_history',
      params: {'p_id': id},
    ) as List)
      (body: row['body'].toString(), at: DateTime.parse(row['at'].toString())),
  ];

  static Future<String> transcribe(String id) async {
    final response = await supabase.functions.invoke(
      'colombe-transcrire',
      body: {'message': id},
    );
    return ((response.data as Map)['text'] as String).trim();
  }

  static String transcribeError(Object error) {
    if (error is FunctionException) {
      return switch (error.status) {
        410 || 404 => 'Ce vocal n’est plus sur le serveur.',
        429 => 'Limite de 30 demandes par jour atteinte.',
        502 || 503 => 'La transcription n’est pas encore disponible.',
        _ => 'Transcription impossible pour le moment.',
      };
    }
    return 'Transcription impossible. Vérifiez la connexion.';
  }

  /// Prévient les autres que leurs messages sont arrivés sur cet appareil.
  static Future<void> markDelivered() async {
    try {
      await supabase.rpc('colombe_mark_delivered');
    } catch (_) {
      // Sans réseau, ce sera fait à la prochaine ouverture.
    }
  }

  static Future<void> edit(String id, String body) => supabase.rpc(
    'colombe_edit_message',
    params: {'p_id': id, 'p_body': body},
  );

  /// Supprime pour tous. Le fichier joint quitte aussi le serveur et cet appareil.
  static Future<void> delete(String id) async {
    final path = await supabase.rpc(
      'colombe_delete_message',
      params: {'p_id': id},
    );
    if (path is String && path.isNotEmpty) {
      await MediaService.removeRemote(path);
    }
    await MediaStore.delete(id);
  }

  static Future<void> report(String id, String reason) => supabase.rpc(
    'colombe_report_message',
    params: {'p_id': id, 'p_reason': reason},
  );

  static Future<void> react(String id, String? emoji) => supabase.rpc(
    'colombe_react',
    params: {'p_message_id': id, 'p_emoji': emoji},
  );

  /// Texte sous le nom : « en ligne », « vu à 14:05 », ou null si la personne le cache.
  static String? presenceLabel(Map<dynamic, dynamic> row, DateTime now) {
    if (row['visible'] != true) return null;
    if (row['online'] == true) return 'en ligne';
    final seen = DateTime.tryParse(row['last_seen']?.toString() ?? '')
        ?.toLocal();
    if (seen == null) return null;
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(seen.hour)}:${two(seen.minute)}';
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(seen.year, seen.month, seen.day)).inDays;
    if (days <= 0) return 'vu à $time';
    if (days == 1) return 'vu hier à $time';
    return 'vu le ${two(seen.day)}/${two(seen.month)}';
  }

  /// Vrai si réessayer ne servira à rien (personne bloquée, compte arrêté…).
  static bool isRefused(Object error) =>
      error is PostgrestException && error.code == '42501';

  static Future<String> createGroup(String title, List<String> members) async =>
      (await supabase.rpc(
        'colombe_create_group',
        params: {'p_title': title, 'p_members': members},
      )).toString();

  static Future<int> addToGroup(String id, List<String> members) async =>
      (await supabase.rpc(
        'colombe_group_add',
        params: {'p_conversation': id, 'p_members': members},
      ) as int);

  static Future<void> renameGroup(String id, String title) => supabase.rpc(
    'colombe_group_rename',
    params: {'p_conversation': id, 'p_title': title},
  );

  static Future<void> setGroupRole(String id, String user, String role) =>
      supabase.rpc(
        'colombe_group_set_role',
        params: {'p_conversation': id, 'p_user': user, 'p_role': role},
      );

  static Future<void> removeFromGroup(String id, String user) => supabase.rpc(
    'colombe_group_remove',
    params: {'p_conversation': id, 'p_user': user},
  );

  static String groupError(Object error) {
    final text = error.toString();
    if (text.contains('group_title_invalid')) {
      return 'Choisissez un nom de 2 à 60 caractères.';
    }
    if (text.contains('group_needs_members')) {
      return 'Ajoutez au moins une personne de votre école ou de vos discussions.';
    }
    if (text.contains('group_full')) return 'Un groupe accepte 256 personnes.';
    if (text.contains('too_many_groups')) {
      return 'Vous avez déjà créé 10 groupes aujourd’hui.';
    }
    return 'Action impossible. Vérifiez votre connexion.';
  }
}

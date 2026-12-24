import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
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

  static Future<void> edit(String id, String body) => supabase.rpc(
    'colombe_edit_message',
    params: {'p_id': id, 'p_body': body},
  );

  static Future<void> delete(String id) =>
      supabase.rpc('colombe_delete_message', params: {'p_id': id});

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

  /// Les personnes avec qui j'ai déjà une conversation : les seules qu'on peut ajouter à un groupe.
  static Future<List<Map<String, dynamic>>> contacts() async {
    final me = supabase.auth.currentUser!.id;
    final rows = await supabase
        .from('conversation_members')
        .select('user_id, conversations!inner(kind)')
        .eq('conversations.kind', 'direct')
        .neq('user_id', me);
    final ids = {for (final row in rows) row['user_id'].toString()}.toList();
    if (ids.isEmpty) return const [];
    return supabase
        .from('profiles')
        .select('id, display_name, username, avatar_url, avatar_design')
        .inFilter('id', ids)
        .order('display_name');
  }

  static String groupError(Object error) {
    final text = error.toString();
    if (text.contains('group_title_invalid')) {
      return 'Choisissez un nom de 2 à 60 caractères.';
    }
    if (text.contains('group_needs_members')) {
      return 'Ajoutez au moins une personne avec qui vous parlez déjà.';
    }
    if (text.contains('group_full')) return 'Un groupe accepte 256 personnes.';
    if (text.contains('too_many_groups')) {
      return 'Vous avez déjà créé 10 groupes aujourd’hui.';
    }
    return 'Action impossible. Vérifiez votre connexion.';
  }
}

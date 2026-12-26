import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
import '../services/contact_service.dart';
import '../utils/ui_helpers.dart';
import 'chat_page.dart';
import 'contact_pages.dart';

/// Ouvre la discussion privée avec une personne.
/// Si elle ne me connaît pas encore, elle reçoit d'abord une demande.
Future<void> openPrivateChat(
  BuildContext context, {
  required String userId,
  required String name,
}) async {
  Future<String?> start() async {
    try {
      return (await supabase.rpc(
        'create_direct_conversation',
        params: {'other_user_id': userId},
      )).toString();
    } catch (error) {
      if ('$error'.contains('request_needed')) return null;
      rethrow;
    }
  }

  try {
    var conversation = await start();
    if (!context.mounted) return;
    if (conversation == null) {
      final message = await askContactMessage(context, name);
      if (message == null) return;
      final result = await ContactService.request(userId, message);
      if (!context.mounted) return;
      if (result == 'sent') {
        showMsg(
          context,
          'Demande envoyée. Vous pourrez parler si $name accepte.',
        );
        return;
      }
      conversation = await start();
      if (conversation == null || !context.mounted) return;
    }
    final id = conversation;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            ChatPage(conversationId: id, title: name, counterpartId: userId),
      ),
    );
  } catch (error) {
    if (context.mounted) {
      showMsg(context, ContactService.friendlyError(error), isError: true);
    }
  }
}

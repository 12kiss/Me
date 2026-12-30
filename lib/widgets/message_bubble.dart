import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui.dart';

import '../services/emojis.dart';
import 'emoji_tray.dart';
import '../services/language_service.dart';
import '../services/media_service.dart';
import '../services/place_reader.dart';
import 'media_content.dart';
import 'message_extras.dart';
import 'colombe_gif.dart';
import 'nuit.dart';

const messageReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// La position reçue : on touche pour ouvrir la carte.
class _PlaceCard extends StatelessWidget {
  const _PlaceCard(this.place, {required this.ink, required this.soft});
  final Place place;
  final Color ink, soft;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => launchUrl(
        Uri.parse(place.link),
        mode: LaunchMode.externalApplication,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const GlowIcon(Icons.place_rounded, color: Nuit.rouge, size: 48),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Position',
                    style: TextStyle(
                      color: ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Toucher pour ouvrir la carte',
                    style: TextStyle(color: soft, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Un sticker se pose sur la discussion, sans bulle autour.
bool isSticker(Map<String, dynamic> message) =>
    ColombeGif.find('${MediaService.of(message)?['code']}')?.sticker ?? false;

enum MessageAction {
  reply,
  copy,
  translate,
  save,
  forward,
  edit,
  delete,
  hide,
  report,
}

/// Ce que l'on peut faire sur un message. Le serveur vérifie aussi ces règles.
Set<MessageAction> actionsFor({
  required Map<String, dynamic> message,
  required bool mine,
  required DateTime now,
}) {
  final deleted = message['deleted_at'] != null;
  final pending = message['delivery_state'] == 'pending';
  final local = message['id']?.toString().startsWith('local_') ?? true;
  if (deleted || pending || local) {
    return deleted && !local
        ? const {MessageAction.hide}
        : const {MessageAction.copy};
  }
  final sent = DateTime.tryParse(message['created_at']?.toString() ?? '');
  final age = sent == null ? const Duration(days: 999) : now.difference(sent);
  final media = MediaService.of(message);
  return {
    MessageAction.reply,
    if (media == null) ...[MessageAction.copy, MessageAction.translate],
    if (media != null && media['kind'] != 'gif') MessageAction.save,
    if (media == null || media['kind'] == 'photo') MessageAction.forward,
    if (mine && media == null && age < const Duration(minutes: 15))
      MessageAction.edit,
    if (mine && age < const Duration(hours: 48)) MessageAction.delete,
    MessageAction.hide,
    if (!mine) MessageAction.report,
  };
}

class MessageChoice {
  final MessageAction? action;
  final String? reaction;
  const MessageChoice({this.action, this.reaction});
}

Future<MessageChoice?> showMessageActions(
  BuildContext context, {
  required Set<MessageAction> actions,
  required String? myReaction,
}) {
  const labels = {
    MessageAction.reply: (Icons.reply_rounded, 'Répondre'),
    MessageAction.copy: (Icons.copy_rounded, 'Copier'),
    MessageAction.translate: (Icons.translate_rounded, 'Traduire'),
    MessageAction.save: (
      Icons.download_rounded,
      'Enregistrer dans mon appareil',
    ),
    MessageAction.forward: (Icons.shortcut_rounded, 'Transférer'),
    MessageAction.edit: (Icons.edit_outlined, 'Modifier'),
    MessageAction.delete: (Icons.delete_outline_rounded, 'Supprimer pour tous'),
    MessageAction.hide: (Icons.delete_outline_rounded, 'Supprimer pour moi'),
    MessageAction.report: (Icons.flag_outlined, 'Signaler'),
  };
  const red = {MessageAction.delete, MessageAction.hide};
  return showModalBottomSheet<MessageChoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (actions.contains(MessageAction.reply))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  children: [
                    for (final emoji in [
                      ...messageReactions,
                      if (myReaction != null &&
                          !messageReactions.contains(myReaction))
                        myReaction,
                    ])
                      IconButton(
                        tooltip: tr(
                          emoji == myReaction
                              ? 'Retirer $emoji'
                              : 'Réagir $emoji',
                        ),
                        isSelected: emoji == myReaction,
                        style: IconButton.styleFrom(
                          backgroundColor: emoji == myReaction
                              ? Theme.of(context).colorScheme.primaryContainer
                              : null,
                        ),
                        onPressed: () => Navigator.pop(
                          context,
                          MessageChoice(
                            reaction: emoji == myReaction ? '' : emoji,
                          ),
                        ),
                        icon: Text(emoji, style: const TextStyle(fontSize: 26)),
                      ),
                    IconButton(
                      tooltip: tr('Tous les emojis'),
                      onPressed: () async {
                        final emoji = await pickEmoji(context);
                        if (emoji != null && context.mounted) {
                          Navigator.pop(
                            context,
                            MessageChoice(reaction: emoji),
                          );
                        }
                      },
                      icon: const Icon(Icons.add_reaction_outlined, size: 26),
                    ),
                  ],
                ),
              ),
            for (final entry in labels.entries)
              if (actions.contains(entry.key))
                ListTile(
                  iconColor: red.contains(entry.key) ? Nuit.alerte : Nuit.aqua,
                  textColor: red.contains(entry.key) ? Nuit.alerte : Nuit.fort,
                  leading: Icon(entry.value.$1),
                  title: Text(translate(context, entry.value.$2)),
                  onTap: () =>
                      Navigator.pop(context, MessageChoice(action: entry.key)),
                ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

/// Texte, citation, réactions, heure et état d'envoi d'un message.
class MessageContent extends StatelessWidget {
  const MessageContent({
    super.key,
    required this.message,
    required this.mine,
    this.quotedAuthor,
    this.quotedText,
    this.reactions = const {},
    this.read = false,
    this.delivered = false,
    this.votes = const [],
    this.me = '',
    this.nameOf,
    this.onVote,
    this.onHistory,
    this.onDiscard,
    this.preview,
  });
  final Uint8List? preview;
  final Map<String, dynamic> message;
  final bool mine;
  final String? quotedAuthor;
  final String? quotedText;
  final Map<String, int> reactions;
  final bool read;
  final bool delivered;
  final List<PollVote> votes;
  final String me;
  final String Function(String user)? nameOf;
  final ValueChanged<int?>? onVote;
  final VoidCallback? onHistory;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final deleted = message['deleted_at'] != null;
    final media = MediaService.of(message);
    final hasCaption =
        media?['kind'] != 'gif' &&
        !const ['📷 Photo', '🎤 Message vocal'].contains(message['body']);
    final pending = message['delivery_state'] == 'pending';
    final failed = message['failed'] == true;
    final time = DateTime.tryParse(message['created_at']?.toString() ?? '')
        ?.toLocal();
    // Un sticker n'a pas de bulle : l'heure s'écrit sur le fond.
    final onBlue = mine && !isSticker(message);
    final ink = onBlue ? Colors.white : Nuit.fort;
    final soft = onBlue ? const Color(0xD9FFFFFF) : Nuit.soft;
    // Un, deux ou trois emojis seuls s'affichent en grand.
    final body = (message['body'] ?? '').toString();
    final big = !deleted && media == null && onlyEmojis(body)
        ? switch (body.replaceAll(RegExp(r'\s'), '').characters.length) {
            1 => 52.0,
            2 || 3 => 40.0,
            _ => null,
          }
        : null;
    // On traduit nos mots (« Message vocal »), jamais ceux d'une personne.
    final ours =
        deleted ||
        const ['📷 Photo', '🎤 Message vocal'].contains(body) ||
        body.startsWith('⏳ Les nouveaux messages ');
    final text = Text.user(
      ours ? tr(deleted ? 'Message supprimé' : body) : body,
      style: TextStyle(
        fontSize: big ?? 16,
        height: big == null ? 1.32 : 1.2,
        fontWeight: media?['kind'] == 'poll' ? FontWeight.w800 : null,
        color: deleted ? soft : ink,
        fontStyle: deleted ? FontStyle.italic : null,
      ),
    );
    final meta = time == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (message['edited_at'] != null && !deleted)
                Semantics(
                  button: onHistory != null,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onHistory,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'modifié',
                              style: TextStyle(
                                decoration: onHistory == null
                                    ? null
                                    : TextDecoration.underline,
                                decorationColor: soft,
                              ),
                            ),
                            const TextSpan(text: ' · '),
                          ],
                        ),
                        style: TextStyle(fontSize: 11, color: soft),
                      ),
                    ),
                  ),
                ),
              Text(
                DateFormat('HH:mm').format(time),
                style: TextStyle(fontSize: 11, color: soft),
              ),
              if (mine && !deleted) ...[
                const SizedBox(width: 4),
                Icon(
                  failed
                      ? Icons.error_outline_rounded
                      : pending
                      ? Icons.schedule
                      : read || delivered
                      ? Icons.done_all_rounded
                      : Icons.check_rounded,
                  size: 14,
                  color: read && !pending ? const Color(0xFF8FF3FF) : soft,
                  semanticLabel: tr(
                    failed
                        ? 'Échec'
                        : pending
                        ? 'En attente'
                        : read
                        ? 'Lu'
                        : delivered
                        ? 'Reçu'
                        : 'Envoyé',
                  ),
                ),
              ],
              if (failed)
                Text(
                  ' Toucher pour réessayer',
                  style: TextStyle(fontSize: 12, color: ink),
                ),
              if (pending && onDiscard != null)
                IconButton(
                  tooltip: tr('Supprimer le message en attente'),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: onDiscard,
                  icon: Icon(Icons.delete_outline, size: 17, color: ink),
                ),
            ],
          );
    // L'heure se place au bout de la dernière ligne quand il y a la place.
    final place = deleted || media != null ? null : Place.of(body);
    final inline =
        meta != null && media == null && place == null && reactions.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (quotedText != null && !deleted)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: mine ? .13 : .07),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  quotedAuthor ?? 'Membre',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                Text.user(
                  quotedText!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: soft),
                ),
              ],
            ),
          ),
        if (media?['kind'] == 'gif')
          GifContent(key: ValueKey('gif_${message['id']}'), '${media!['code']}')
        else if (media?['kind'] == 'photo')
          PhotoContent(
            key: ValueKey('photo_${message['id']}'),
            message: message,
            preview: preview,
          )
        else if (media?['kind'] == 'voice')
          VoiceContent(
            key: ValueKey('voice_${message['id']}'),
            message: message,
            mine: mine,
          ),
        if (media?['kind'] == 'voice' &&
            !pending &&
            !(message['id']?.toString().startsWith('local_') ?? true))
          VoiceTranscript(
            key: ValueKey('texte_${message['id']}'),
            messageId: message['id'].toString(),
            ink: ink,
          ),
        if (media != null && hasCaption && media['kind'] != 'poll')
          const SizedBox(height: 6),
        if (place != null)
          _PlaceCard(place, ink: ink, soft: soft)
        else if (inline)
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            runSpacing: 1,
            children: [text, meta],
          )
        else if (media == null || hasCaption)
          text,
        if (media?['kind'] == 'poll')
          PollContent(
            options: [
              for (final x in media!['options'] as List? ?? const []) '$x',
            ],
            votes: votes,
            me: me,
            ink: ink,
            nameOf: nameOf ?? (_) => 'Membre',
            onVote: onVote,
          ),
        if (reactions.isNotEmpty && !deleted)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 4,
              children: [
                for (final entry in reactions.entries)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: mine ? .16 : .08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      entry.value > 1
                          ? '${entry.key} ${entry.value}'
                          : entry.key,
                      style: TextStyle(fontSize: 13, color: ink),
                    ),
                  ),
              ],
            ),
          ),
        if (meta != null && !inline) ...[const SizedBox(height: 3), meta],
      ],
    );
  }
}

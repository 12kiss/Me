import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/media_service.dart';
import '../services/notice_service.dart';
import '../ui.dart';
import '../widgets/media_content.dart';
import '../widgets/nuit.dart';

typedef ChatRow = Map<String, dynamic>;

/// Ce que le groupe de classe demande au serveur. Remplacé dans les essais.
class ClassChat {
  const ClassChat(this.school, this.klass);
  final String school, klass;
  static const _bucket = 'school-chat';

  String get me => supabase.auth.currentUser?.id ?? '';

  Stream<List<ChatRow>> messages() => supabase
      .from('school_messages')
      .stream(primaryKey: ['id'])
      .eq('class_id', klass)
      .order('created_at', ascending: false)
      .limit(100);

  Future<ChatRow> people() async => ChatRow.from(
    await supabase.rpc('colombe_class_people', params: {'p_class': klass})
        as Map,
  );

  Future<void> send(String body) => supabase.from('school_messages').insert({
    'school_id': school,
    'class_id': klass,
    'sender_id': me,
    'body': body,
  });

  Future<void> media(OutgoingMedia media) async {
    final path =
        '$school/$klass/$me/${media.clientMessageId}.${media.extension}';
    try {
      await supabase.storage
          .from(_bucket)
          .uploadBinary(
            path,
            media.bytes,
            fileOptions: FileOptions(contentType: media.contentType),
          );
    } on StorageException catch (error) {
      if (error.statusCode != '409' &&
          !error.message.toLowerCase().contains('exists')) {
        rethrow;
      }
    }
    await supabase.rpc(
      'colombe_class_media',
      params: {
        'p_class': klass,
        'p_id': media.clientMessageId,
        'p_path': path,
        'p_kind': media.kind,
        'p_caption': media.caption,
        'p_duration': media.durationMs,
        'p_wave': media.wave,
        'p_width': media.width,
        'p_height': media.height,
      },
    );
  }

  Future<void> remove(String id) async {
    final path = await supabase.rpc(
      'colombe_class_message_delete',
      params: {'p_id': id},
    );
    if (path is! String) return;
    try {
      await supabase.storage.from(_bucket).remove([path]);
    } catch (_) {
      // Plus aucun message ne le montre.
    }
  }
}

/// Le groupe d'une classe : qui parle, des photos et des vocaux.
class SchoolChatPage extends StatefulWidget {
  const SchoolChatPage({
    super.key,
    required this.school,
    required this.classId,
    required this.title,
    this.chat,
  });
  final String school, classId, title;
  final ClassChat? chat;
  @override
  State<SchoolChatPage> createState() => _SchoolChatPageState();
}

class _SchoolChatPageState extends State<SchoolChatPage> {
  late final _chat = widget.chat ?? ClassChat(widget.school, widget.classId);
  final _input = TextEditingController();
  late final Stream<List<ChatRow>> _messages = _chat.messages();
  final _waiting = <OutgoingMedia>[];
  Map<Object?, ChatRow> _people = {};
  bool _sending = false, _recording = false, _moderate = false;

  @override
  void initState() {
    super.initState();
    NoticeService.entered('class:${widget.classId}');
    unawaited(_who());
  }

  @override
  void dispose() {
    NoticeService.left('class:${widget.classId}');
    _input.dispose();
    super.dispose();
  }

  Future<void> _who() async {
    try {
      final found = await _chat.people();
      if (!mounted) return;
      setState(() {
        _moderate = found['moderate'] == true;
        _people = {
          for (final p in found['people'] as List)
            (p as Map)['id']: ChatRow.from(p),
        };
      });
    } catch (_) {
      // Les messages restent lisibles, sans les noms.
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _chat.send(body);
      _input.clear();
    } catch (_) {
      if (mounted) {
        _say('Envoi impossible. Vérifiez votre accès à la classe.');
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _photo() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (file == null) return;
      final caption = _input.text.trim();
      final media = await preparePhoto(
        await file.readAsBytes(),
        caption: caption,
      );
      if (!mounted) return;
      _input.clear();
      await _post(media);
    } catch (_) {
      if (mounted) _say('Photo impossible à préparer.');
    }
  }

  Future<String> _voicePath(String extension) async {
    if (kIsWeb) return '';
    final file = await MediaStore.file('classe', extension);
    await file!.parent.create(recursive: true);
    return file.path;
  }

  Future<void> _post(OutgoingMedia media) async {
    setState(() {
      _recording = false;
      media.failed = false;
      if (!_waiting.contains(media)) _waiting.add(media);
    });
    try {
      await _chat.media(media);
      if (mounted) setState(() => _waiting.remove(media));
    } catch (error) {
      if (!mounted) return;
      setState(() => media.failed = true);
      _say(MediaService.friendlyError(error));
    }
  }

  Future<void> _menu(ChatRow row) async {
    final mine = row['sender_id'] == _chat.me;
    if (row['deleted_at'] != null || !(mine || _moderate)) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer ce message ?'),
        content: const Text('Il disparaît pour toute la classe.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await _chat.remove('${row['id']}');
    } catch (_) {
      if (mounted) _say('Suppression impossible pour le moment.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.user(widget.title),
          if (_people.isNotEmpty)
            Text(
              '${_people.length} personnes',
              style: const TextStyle(fontSize: 13, color: Nuit.soft),
            ),
        ],
      ),
    ),
    body: Column(
      children: [
        Expanded(
          child: StreamBuilder<List<ChatRow>>(
            stream: _messages,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('Discussion indisponible.'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = [
                for (final m in _waiting.reversed)
                  m.toRow(widget.classId, _chat.me),
                ...snapshot.data!,
              ];
              return ListView.builder(
                reverse: true,
                padding: EdgeInsets.symmetric(
                  horizontal: sideRoom(context, most: 828, least: 8),
                  vertical: 8,
                ),
                itemCount: rows.length,
                itemBuilder: (context, index) => _bubble(rows[index]),
              );
            },
          ),
        ),
        if (_recording)
          VoiceRecorderBar(
            path: _voicePath,
            onDone: _post,
            onCancel: (problem) {
              setState(() => _recording = false);
              if (problem != null) _say(problem);
            },
          )
        else
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: sideRoom(context, most: 828, least: 8),
                vertical: 8,
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Envoyer une photo'),
                    onPressed: _photo,
                    icon: const Icon(Icons.photo_rounded),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 5000,
                      decoration: InputDecoration(
                        hintText: tr('Message de classe'),
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder(
                    valueListenable: _input,
                    builder: (_, value, _) => value.text.trim().isEmpty
                        ? RoundAction(
                            icon: Icons.mic_rounded,
                            color: Nuit.violet,
                            tooltip: tr('Message vocal'),
                            onPressed: () => setState(() => _recording = true),
                          )
                        : RoundAction(
                            icon: Icons.send_rounded,
                            color: Nuit.bleu,
                            tooltip: tr('Envoyer'),
                            busy: _sending,
                            onPressed: _send,
                          ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _bubble(ChatRow raw) {
    final mine = raw['sender_id'] == _chat.me;
    final pending = raw['delivery_state'] == 'pending';
    final row = raw['media'] is Map && !pending
        ? {
            ...raw,
            'media': {...raw['media'] as Map, 'bucket': 'school-chat'},
          }
        : raw;
    final media = MediaService.of(row);
    final person = _people[raw['sender_id']];
    final at = DateTime.tryParse('${raw['created_at']}')?.toLocal();
    final waiting = pending
        ? _waiting
              .where((m) => m.clientMessageId == raw['client_message_id'])
              .firstOrNull
        : null;
    final words = '${raw['body']}';
    final bare =
        media != null && (words == '📷 Photo' || words == '🎤 Message vocal');
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _menu(raw),
        onTap: waiting?.failed == true ? () => _post(waiting!) : null,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: BoxDecoration(
            gradient: mine ? Nuit.bulle : null,
            color: mine ? null : Nuit.raised,
            borderRadius: BorderRadius.circular(18),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: mine ? Colors.white : Nuit.fort),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!mine)
                  Text.user(
                    [
                      person?['name'] ?? '…',
                      if (person != null && person['role'] != 'student')
                        tr(
                          person['role'] == 'admin'
                              ? 'Direction'
                              : 'Enseignant',
                        ),
                    ].join(' · '),
                    style: const TextStyle(
                      color: Nuit.aqua,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (media?['kind'] == 'photo')
                  PhotoContent(
                    key: ValueKey(raw['id']),
                    message: row,
                    preview: waiting?.bytes,
                  ),
                if (media?['kind'] == 'voice')
                  VoiceContent(
                    key: ValueKey(raw['id']),
                    message: row,
                    mine: mine,
                  ),
                if (raw['deleted_at'] != null)
                  const Text(
                    'Message supprimé',
                    style: TextStyle(fontStyle: FontStyle.italic),
                  )
                else if (!bare)
                  Text.user(words),
                Text.user(
                  waiting?.failed == true
                      ? tr('Toucher pour réessayer')
                      : pending
                      ? '…'
                      : at == null
                      ? ''
                      : '${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')}',
                  style: TextStyle(
                    fontSize: 11,
                    color: mine ? Colors.white70 : Nuit.soft,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

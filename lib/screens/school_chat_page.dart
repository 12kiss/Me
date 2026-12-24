import 'package:material_ui/material_ui.dart';

import '../widgets/nuit.dart';

import '../config/supabase_config.dart';
import '../services/notice_service.dart';

class SchoolChatPage extends StatefulWidget {
  const SchoolChatPage({
    super.key,
    required this.school,
    required this.classId,
    required this.title,
  });
  final String school, classId, title;
  @override
  State<SchoolChatPage> createState() => _SchoolChatPageState();
}

class _SchoolChatPageState extends State<SchoolChatPage> {
  final _input = TextEditingController();
  late final Stream<List<Map<String, dynamic>>> _messages;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    NoticeService.entered('class:${widget.classId}');
    _messages = supabase
        .from('school_messages')
        .stream(primaryKey: ['id'])
        .eq('class_id', widget.classId)
        .order('created_at', ascending: false)
        .limit(100);
  }

  @override
  void dispose() {
    NoticeService.left('class:${widget.classId}');
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    final user = supabase.auth.currentUser;
    if (body.isEmpty || user == null || _sending) return;
    setState(() => _sending = true);
    try {
      await supabase.from('school_messages').insert({
        'school_id': widget.school,
        'class_id': widget.classId,
        'sender_id': user.id,
        'body': body,
      });
      _input.clear();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Envoi impossible. Vérifiez votre accès à la classe.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Column(
      children: [
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _messages,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('Discussion indisponible.'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = snapshot.data!;
              return ListView.builder(
                reverse: true,
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final mine =
                      row['sender_id'] == supabase.auth.currentUser?.id;
                  return Align(
                    alignment: mine
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.all(5),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: mine ? Nuit.mine : null,
                        color: mine ? null : const Color(0xFF202A5C),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        row['body'].toString(),
                        style: TextStyle(color: mine ? Nuit.ink : Colors.white),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    maxLength: 5000,
                    decoration: const InputDecoration(
                      hintText: 'Message de classe',
                      counterText: '',
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

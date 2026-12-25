import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
import '../services/chat_service.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';

typedef ForwardTarget = ({String id, String title, bool group, String? person});

/// Choisir la discussion qui reçoit le message.
class ForwardPage extends StatefulWidget {
  const ForwardPage({super.key, required this.except, this.load});
  final String except;
  final Future<List<ForwardTarget>> Function()? load;

  @override
  State<ForwardPage> createState() => _ForwardPageState();
}

class _ForwardPageState extends State<ForwardPage> {
  late Future<List<ForwardTarget>> _chats = _load();
  String _search = '';

  Future<List<ForwardTarget>> _load() =>
      widget.load?.call() ?? ChatService.mine(supabase.auth.currentUser!.id);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Transférer à')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: TextField(
            onChanged: (value) => setState(() => _search = value),
            decoration: const InputDecoration(
              hintText: 'Rechercher',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _chats,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(() => _chats = _load()),
                    child: const Text('Connexion impossible. Réessayer'),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final query = _search.trim().toLowerCase();
              final chats = [
                for (final chat in snapshot.data!)
                  if (chat.id != widget.except &&
                      chat.title.toLowerCase().contains(query))
                    chat,
              ];
              if (chats.isEmpty) {
                return const Center(child: Text('Aucune autre discussion.'));
              }
              return ListView(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final chat in chats)
                    GlowCard(
                      color: Nuit.of(chat.title),
                      onTap: () => Navigator.pop(context, chat),
                      child: ListTile(
                        leading: ColombeAvatar(
                          name: chat.title,
                          radius: 22,
                          group: chat.group,
                        ),
                        title: Text(chat.title),
                        trailing: const Icon(Icons.send_rounded),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/ai_memory.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';

/// Mes discussions avec COLOMBE IA, et ce qu'elle retient. Rend la discussion à reprendre.
class AiHistoryPage extends StatefulWidget {
  const AiHistoryPage({super.key});

  @override
  State<AiHistoryPage> createState() => _AiHistoryPageState();
}

class _AiHistoryPageState extends State<AiHistoryPage> {
  List<AiChat>? _chats;
  bool _on = true;
  String _notes = '';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    try {
      final (chats, memory) = await (AiMemory.chats(), AiMemory.read()).wait;
      if (!mounted) return;
      setState(() {
        _chats = chats;
        _on = memory.on;
        _notes = memory.notes;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _do(Future<void> Function() work) async {
    try {
      await work();
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Ça n’a pas marché. Vérifie Internet.', isError: true);
      }
    }
    await _read();
  }

  Future<bool> _sure(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Effacer'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _remove(AiChat chat) async {
    if (await _sure(
      'Effacer cette discussion ?',
      '« ${chat.title} » disparaît pour toujours. L’essentiel déjà retenu reste, sauf si tu choisis « Tout oublier ».',
    )) {
      await _do(() => AiMemory.remove(chat.id));
    }
  }

  Future<void> _forget() async {
    if (await _sure(
      'Tout oublier ?',
      'COLOMBE IA efface toutes vos discussions et tout ce qu’elle a retenu. On ne peut pas revenir en arrière.',
    )) {
      await _do(AiMemory.forget);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chats = _chats;
    return Scaffold(
      appBar: AppBar(title: const GlowTitle('Mes discussions', size: 24)),
      body: _failed
          ? Center(
              child: TextButton(
                onPressed: _read,
                child: const Text('Pas de connexion. Réessayer'),
              ),
            )
          : chats == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  title: const Text(
                    'Se souvenir de nos discussions',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Pour reprendre un cours ou un exercice plus tard.',
                  ),
                  value: _on,
                  onChanged: (on) => _do(() => AiMemory.remember(on)),
                ),
                if (_notes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  GlowCard(
                    color: Nuit.violet,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Ce que COLOMBE retient',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Text(_notes, style: const TextStyle(height: 1.45)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (chats.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Aucune discussion gardée pour le moment.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Nuit.soft),
                    ),
                  ),
                for (final (i, chat) in chats.indexed)
                  GlowRow(
                    icon: Icons.forum_rounded,
                    color: Nuit.at(i),
                    title: chat.title,
                    subtitle: sinceDay(chat.at, DateTime.now()),
                    trailing: IconButton(
                      tooltip: 'Effacer cette discussion',
                      onPressed: () => _remove(chat),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                    onTap: () => Navigator.pop(context, chat),
                  ),
                if (chats.isNotEmpty || _notes.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: _forget,
                    icon: const Icon(Icons.delete_sweep_rounded),
                    label: const Text('Tout oublier'),
                  ),
                ],
                const SizedBox(height: 16),
                const Text(
                  'Dans COLOMBE, toi seul vois ces discussions. Elles partent chez l’assistant IA quand vous reprenez. Il ne doit pas retenir de mot de passe, d’adresse ni de secret, mais évite d’en écrire.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Nuit.soft),
                ),
              ],
            ),
    );
  }
}

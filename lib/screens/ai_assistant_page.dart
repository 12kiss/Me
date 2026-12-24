import 'package:material_ui/material_ui.dart';

import '../services/colombe_ai_service.dart';

class AiAssistantPage extends StatefulWidget {
  const AiAssistantPage({super.key});

  @override
  State<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends State<AiAssistantPage> {
  final _prompt = TextEditingController();
  final _scroll = ScrollController();
  final List<_AiMessage> _messages = [];
  bool _sending = false;

  @override
  void dispose() {
    _prompt.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _prompt.text.trim();
    if (text.isEmpty || _sending) return;
    final history = [
      for (final message in _messages.where((m) => !m.failed))
        {
          'role': message.isUser ? 'user' : 'assistant',
          'text': message.text.length > 1500
              ? message.text.substring(0, 1500)
              : message.text,
        },
    ];
    setState(() {
      _messages.add(_AiMessage(text, isUser: true));
      _sending = true;
      _prompt.clear();
    });
    try {
      final answer = await ColombeAiService.ask(
        text,
        history: history.length > 8
            ? history.sublist(history.length - 8)
            : history,
      );
      if (!mounted) return;
      setState(() => _messages.add(_AiMessage(answer)));
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _messages.add(_AiMessage(_friendlyError(error), failed: true)),
      );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.animateTo(
              _scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
            );
          }
        });
      }
    }
  }

  String _friendlyError(Object error) {
    final message = error.toString();
    if (message.contains('daily_limit_reached')) {
      return 'Vous avez utilisé vos 30 questions du jour. Revenez demain, ou relisez vos échanges.';
    }
    if (message.contains('colombe-ai') ||
        message.contains('FunctionException')) {
      return 'Le service IA n’est pas encore configuré. L’équipe doit déployer la fonction sécurisée et ajouter la clé du fournisseur dans les secrets Supabase.';
    }
    return 'Je n’ai pas pu joindre l’assistant. Vérifiez votre connexion puis réessayez.';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('COLOMBE IA')),
    body: Column(
      children: [
        Container(
          width: double.infinity,
          color: const Color(0xFFEAF4F2),
          padding: const EdgeInsets.all(12),
          child: const Text(
            'Assistant pédagogique. Évitez d’envoyer des informations personnelles ou confidentielles.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12),
          ),
        ),
        Expanded(
          child: _messages.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      children: [
                        const Text(
                          'Je t’explique, tu apprends.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Je ne fais pas les devoirs à ta place : je t’aide à trouver.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final idea in const [
                              'Explique-moi les fractions',
                              'Interroge-moi en géographie',
                              'Aide-moi à organiser mes révisions',
                            ])
                              ActionChip(
                                label: Text(idea),
                                onPressed: () {
                                  _prompt.text = idea;
                                  _send();
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: _messages.length + (_sending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _messages.length) {
                      return const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    final message = _messages[index];
                    return Align(
                      alignment: message.isUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 560),
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: message.isUser
                              ? const Color(0xFF087F70)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: SelectableText(
                          message.text,
                          style: TextStyle(
                            color: message.isUser
                                ? Colors.white
                                : Colors.black87,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _prompt,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 4000,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: 'Votre question…',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send),
                  tooltip: 'Envoyer',
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _AiMessage {
  final String text;
  final bool isUser;
  final bool failed;
  const _AiMessage(this.text, {this.isUser = false, this.failed = false});
}

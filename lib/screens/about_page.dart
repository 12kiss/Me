import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';
import 'ai_assistant_page.dart';

const creatorName = 'Ngbadhego David';

/// Qui a créé COLOMBE, et pourquoi. Ni numéro ni adresse personnelle ici.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'À propos',
    child: Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 26),
          decoration: BoxDecoration(
            gradient: Nuit.carte,
            borderRadius: BorderRadius.circular(44),
            border: Border.all(color: const Color(0x59FFFFFF)),
          ),
          child: const OnColor(
            child: Column(
              children: [
                ColombeAvatar(name: creatorName, radius: 56),
                SizedBox(height: 14),
                Text(
                  creatorName,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
                ),
                Text('Créateur de COLOMBE'),
                Text(
                  'Ingénieur informaticien · Bunia, RD Congo',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const SpacePanel(
          child: Text(
            '« J’ai créé COLOMBE pour réunir en un seul endroit les messages et l’école. L’élève, le parent, le professeur et la direction se parlent, partagent les leçons et suivent les progrès ensemble.\n\nJe la veux simple, belle et sûre, pensée chez nous, à Bunia, et ouverte à tous. »',
            style: TextStyle(fontSize: 16, height: 1.5),
          ),
        ),
        GlowRow(
          icon: Icons.mail_rounded,
          color: Nuit.cyan,
          title: 'Nous contacter',
          subtitle: 'Une question, une idée, une école à inscrire',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ContactPage()),
          ),
        ),
      ],
    ),
  );
}

String? contactProblem(String name, String email, String message) {
  if (name.trim().length < 2) return 'Écris ton nom.';
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email.trim())) {
    return 'Vérifie ton adresse e-mail.';
  }
  if (message.trim().length < 5) return 'Écris ton message.';
  return null;
}

class ContactPage extends StatefulWidget {
  const ContactPage({super.key});

  @override
  State<ContactPage> createState() => _ContactPageState();
}

class _ContactPageState extends State<ContactPage> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _message = TextEditingController();
  bool _busy = false;
  bool _sent = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final problem = contactProblem(_name.text, _email.text, _message.text);
    if (problem != null) return showMsg(context, problem, isError: true);
    setState(() => _busy = true);
    try {
      await supabase.functions.invoke(
        'colombe-contact',
        body: {
          'name': _name.text.trim(),
          'email': _email.text.trim(),
          'message': _message.text.trim(),
        },
      );
      if (mounted) setState(() => _sent = true);
    } catch (error) {
      if (mounted) {
        showMsg(
          context,
          '$error'.contains('limit')
              ? 'Trop de messages envoyés. Réessaie dans une heure.'
              : 'Message non envoyé. Vérifie la connexion.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Nous contacter',
    child: _sent
        ? const SpacePanel(
            child: Column(
              children: [
                GlowIcon(
                  Icons.mark_email_read_rounded,
                  color: Nuit.vert,
                  size: 72,
                ),
                SizedBox(height: 12),
                Text(
                  'Message envoyé',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
                Text('La réponse arrivera à ton adresse e-mail.'),
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GlowRow(
                icon: Icons.smart_toy_rounded,
                color: Nuit.violet,
                title: 'Demander d’abord à l’Assistant',
                subtitle: 'Il répond tout de suite aux questions simples',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AiAssistantPage()),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Ton nom'),
              ),
              TextField(
                controller: _email,
                maxLength: 160,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Ton adresse e-mail',
                ),
              ),
              TextField(
                controller: _message,
                maxLength: 2000,
                minLines: 4,
                maxLines: 10,
                decoration: const InputDecoration(labelText: 'Ton message'),
              ),
              const SizedBox(height: 8),
              EnvolButton(
                label: 'Envoyer',
                busy: _busy,
                onPressed: _busy ? null : _send,
              ),
            ],
          ),
  );
}

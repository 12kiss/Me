import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/guide_card.dart';
import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';

const _guides = [
  (
    '🎒 Bien commencer',
    'Ajoute ta photo dans Profil. Ouvre École, choisis ton pays, ton école et ta classe. L’école valide ta demande, puis ton espace s’ouvre.',
  ),
  (
    '📝 Rendre un devoir',
    'Ouvre École, puis Devoirs. Touche le devoir, écris ta réponse et envoie. L’état passe à Rendu, puis à Corrigé.',
  ),
  (
    '🎥 Suivre un cours en vidéo',
    'Ton enseignant lance un appel de groupe. Touche Accepter. Coupe ton micro quand tu écoutes et lève la main pour parler.',
  ),
  (
    '🛡️ Rester en sécurité',
    'Ne donne jamais ton mot de passe. Bloque ou signale une personne depuis sa conversation, et parles-en à un adulte de confiance.',
  ),
];

const _questions = [
  (
    'Comment rejoindre mon école ?',
    'École, puis Choisir un pays et une école. La direction accepte ou refuse la demande.',
  ),
  (
    'Comment suivre mon enfant ?',
    'Dans la page de l’école, demande à être relié à ton enfant. L’école vérifie, puis tu vois uniquement ses informations.',
  ),
  (
    'Mon message reste en attente',
    'La petite horloge signifie que le réseau est coupé. Le message part dès que la connexion revient.',
  ),
  (
    'Puis-je modifier un message ?',
    'Oui. Appuie longtemps dessus. Tu as 15 minutes pour le modifier et 48 heures pour le supprimer pour tous.',
  ),
  (
    'L’assistant fait-il mes devoirs ?',
    'Non. Il explique la leçon et pose des questions pour t’aider à trouver.',
  ),
  (
    'Comment supprimer mon compte ?',
    'Profil, puis Mon compte. Tu as 30 jours pour annuler.',
  ),
];

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
    ),
  );

  Widget _fold(String title, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: ExpansionTile(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(text)],
    ),
  );

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Aide',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title('📘 Guides'),
        for (final (title, text) in _guides) _fold(title, text),
        _title('Questions fréquentes'),
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            gradient: Nuit.envol,
            borderRadius: BorderRadius.circular(26),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.all(18),
            title: const Text(
              '🌐 Ouvrir COLOMBE sur le web',
              style: TextStyle(
                color: Nuit.ink,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            subtitle: const Text(
              'Android, Windows et navigateur',
              style: TextStyle(color: Nuit.ink),
            ),
            onTap: () => launchUrl(
              Uri.parse('https://12kiss.github.io/Me/'),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ),
        for (final (title, text) in _questions) _fold(title, text),
        GlowRow(
          icon: Icons.play_circle_rounded,
          color: Nuit.bleu,
          title: 'Guides en images et en vidéo',
          subtitle: 'Chaque geste, étape par étape',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const GuidesPage()),
          ),
        ),
        GlowRow(
          icon: Icons.account_tree_rounded,
          color: Nuit.violet,
          title: 'Les rôles',
          subtitle: 'L’école, jamais la personne',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const RolesPage()),
          ),
        ),
      ],
    ),
  );
}

class RolesPage extends StatelessWidget {
  const RolesPage({super.key});

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Les rôles',
    child: Column(
      children: [
        for (final (i, (title, text)) in const [
          ('🕊️ COLOMBE', 'crée l’école et son premier administrateur'),
          (
            '🏛️ L’administrateur',
            'accepte les enseignants, les élèves et les parents',
          ),
          ('👩‍🏫 L’enseignant', 'ne voit que ses classes'),
          ('🎒 L’élève', 'ne voit que ses cours et ses notes'),
          ('👪 Le parent', 'suit uniquement son enfant'),
        ].indexed) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Icon(Icons.arrow_downward_rounded, color: Nuit.soft),
            ),
          SpacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${i + 1}. $title',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(text),
              ],
            ),
          ),
        ],
        const Text(
          'La base de données bloque chaque accès selon le rôle.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Nuit.soft),
        ),
      ],
    ),
  );
}

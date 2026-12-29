import '../ui.dart';

import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';
import 'ai_assistant_page.dart';
import 'audio_lessons_page.dart';
import 'calendar_page.dart';
import 'content_pages.dart';
import 'home_page.dart';
import 'payment_page.dart';
import 'school_workspace_page.dart';
import 'whiteboard_page.dart';

/// Une ligne d'un niveau. Sans [open], la fonction n'est pas encore ouverte.
class LevelFeature {
  const LevelFeature(
    this.icon,
    this.color,
    this.title,
    this.subtitle, [
    this.open,
  ]);
  final IconData icon;
  final Color color;
  final String title, subtitle;
  final Widget Function(BuildContext context)? open;
}

Widget Function(BuildContext) _school(SchoolView view) =>
    (context) => SchoolShortcut(
      view: view,
      onSchool: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SchoolWorkspacePage()),
      ),
    );

/// Chaque enfant a sa fiche dans l'espace de son école.
Widget _open(BuildContext context) => const SchoolWorkspacePage();
Widget _audio(BuildContext context) => const AudioLessonsPage();

typedef SchoolLevelSpace = ({
  String title,
  String subtitle,
  IconData icon,
  Color color,
  List<LevelFeature> features,
});

/// Les espaces de la simulation, niveau par niveau.
final schoolLevelSpaces = <SchoolLevelSpace>[
  (
    title: 'Maternelle',
    subtitle: 'Journée de l’enfant',
    icon: Icons.wb_sunny_rounded,
    color: Nuit.rose,
    features: [
      const LevelFeature(
        Icons.schedule_rounded,
        Nuit.vert,
        'Arrivée et départ',
        'Heure notée chaque jour',
        _open,
      ),
      const LevelFeature(
        Icons.verified_user_rounded,
        Nuit.violet,
        'Qui peut venir chercher',
        'Personnes autorisées par les parents',
        _open,
      ),
      const LevelFeature(
        Icons.restaurant_rounded,
        Nuit.orange,
        'Repas et sieste',
        'Résumé de la journée',
        _open,
      ),
      const LevelFeature(
        Icons.health_and_safety_rounded,
        Nuit.rouge,
        'Santé et allergies',
        'Accès limité au personnel concerné',
        _open,
      ),
      const LevelFeature(
        Icons.photo_library_rounded,
        Nuit.bleu,
        'Photos',
        'Seulement avec l’accord des parents',
        _open,
      ),
    ],
  ),
  (
    title: 'Primaire',
    subtitle: 'Apprendre avec les parents',
    icon: Icons.auto_stories_rounded,
    color: Nuit.vert,
    features: [
      LevelFeature(
        Icons.assignment_rounded,
        Nuit.orange,
        'Cahier de devoirs',
        'Visible par le parent',
        _school(SchoolView.homework),
      ),
      const LevelFeature(
        Icons.emoji_events_rounded,
        Nuit.rose,
        'Félicitations',
        'Encourager les progrès',
        _open,
      ),
      const LevelFeature(
        Icons.headphones_rounded,
        Nuit.violet,
        'Leçons audio',
        'Écouter hors connexion',
        _audio,
      ),
      LevelFeature(
        Icons.calendar_month_rounded,
        Nuit.cyan,
        'Emploi du temps',
        'Cours du jour',
        _school(SchoolView.courses),
      ),
      LevelFeature(
        Icons.description_rounded,
        Nuit.bleu,
        'Bulletin',
        'Notes par période',
        _school(SchoolView.report),
      ),
    ],
  ),
  (
    title: 'Secondaire',
    subtitle: 'Matières et examens',
    icon: Icons.science_rounded,
    color: Nuit.bleu,
    features: [
      LevelFeature(
        Icons.functions_rounded,
        Nuit.cyan,
        'Matières et notes',
        'Moyenne calculée',
        _school(SchoolView.dashboard),
      ),
      LevelFeature(
        Icons.event_note_rounded,
        Nuit.rouge,
        'Interrogations et examens',
        'Calendrier de l’école',
        (_) => const CalendarPage(),
      ),
      LevelFeature(
        Icons.groups_rounded,
        Nuit.violet,
        'Projets en groupe',
        'Partager le travail',
        (_) => const HomePage(section: HomeSection.groups),
      ),
      LevelFeature(
        Icons.explore_rounded,
        Nuit.vert,
        'Orientation',
        'En parler avec l’Assistant IA',
        (_) => const AiAssistantPage(),
      ),
      const LevelFeature(
        Icons.gavel_rounded,
        Nuit.orange,
        'Discipline',
        'Visible par la direction et le parent',
        _open,
      ),
    ],
  ),
  (
    title: 'Université',
    subtitle: 'Crédits et recherche',
    icon: Icons.account_balance_rounded,
    color: Nuit.violet,
    features: [
      const LevelFeature(
        Icons.app_registration_rounded,
        Nuit.cyan,
        'Inscription aux cours',
        'École, puis « Mon parcours »',
        _open,
      ),
      LevelFeature(
        Icons.local_library_rounded,
        Nuit.vert,
        'Bibliothèque',
        'PDF et références',
        (_) => const LearningResourcesPage(),
      ),
      const LevelFeature(
        Icons.forum_rounded,
        Nuit.rose,
        'Forums de cours',
        'Dans chaque cours, onglet « Questions »',
        _open,
      ),
      const LevelFeature(
        Icons.upload_file_rounded,
        Nuit.orange,
        'Travaux et mémoire',
        'École, puis « Mon mémoire »',
        _open,
      ),
      const LevelFeature(
        Icons.workspace_premium_rounded,
        Nuit.bleu,
        'Relevé de notes',
        'Crédits validés, en PDF',
        _open,
      ),
      LevelFeature(
        Icons.payments_rounded,
        Nuit.violet,
        'Frais académiques',
        'M-Pesa, Airtel, Orange, Visa',
        (_) => const PaymentPage(),
      ),
    ],
  ),
  (
    title: 'Outils de cours',
    subtitle: 'Pour tous les niveaux',
    icon: Icons.co_present_rounded,
    color: Nuit.orange,
    features: [
      LevelFeature(
        Icons.videocam_rounded,
        Nuit.rouge,
        'Cours en direct',
        'Rejoindre un cours programmé',
        _school(SchoolView.courses),
      ),
      LevelFeature(
        Icons.gesture_rounded,
        Nuit.cyan,
        'Tableau blanc',
        'Écrire et dessiner sur ton écran',
        (_) => const WhiteboardPage(),
      ),
      LevelFeature(
        Icons.poll_rounded,
        Nuit.violet,
        'Sondages',
        'Dans tes groupes, bouton +',
        (_) => const HomePage(section: HomeSection.groups),
      ),
      const LevelFeature(
        Icons.meeting_room_rounded,
        Nuit.vert,
        'Salle d’attente',
        'Le professeur admet les élèves',
        _open,
      ),
      const LevelFeature(
        Icons.dashboard_customize_rounded,
        Nuit.bleu,
        'Sous-salles',
        'Travail en petits groupes',
        _open,
      ),
      const LevelFeature(
        Icons.closed_caption_rounded,
        Nuit.rose,
        'Sous-titres traduits',
        'Suivre dans sa langue',
        _open,
      ),
      const LevelFeature(
        Icons.replay_circle_filled_rounded,
        Nuit.orange,
        'Replay',
        'Ce que le professeur a enregistré',
        _open,
      ),
    ],
  ),
];

/// « Bientôt » : la fonction est prévue, rien n'est encore enregistré.
class SoonBadge extends StatelessWidget {
  const SoonBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0x33FFD48A),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Nuit.attention),
    ),
    child: const Text('Bientôt', style: TextStyle(fontSize: 12)),
  );
}

class SchoolLevelsPage extends StatelessWidget {
  const SchoolLevelsPage({super.key});

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Choisir le niveau',
    child: Column(
      children: [
        for (final level in schoolLevelSpaces)
          GlowRow(
            icon: level.icon,
            color: level.color,
            title: level.title,
            subtitle: level.subtitle,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => SchoolLevelPage(level)),
            ),
          ),
      ],
    ),
  );
}

class SchoolLevelPage extends StatelessWidget {
  const SchoolLevelPage(this.level, {super.key});
  final SchoolLevelSpace level;

  @override
  Widget build(BuildContext context) => SpacePage(
    title: level.title,
    child: Column(
      children: [
        Center(child: GlowIcon(level.icon, color: level.color, size: 76)),
        const SizedBox(height: 10),
        Text(level.subtitle, style: const TextStyle(color: Nuit.soft)),
        const SizedBox(height: 14),
        for (final f in level.features)
          GlowRow(
            icon: f.icon,
            color: f.color,
            title: f.title,
            subtitle: f.subtitle,
            trailing: f.open == null ? const SoonBadge() : null,
            onTap: f.open == null
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: f.open!),
                  ),
          ),
      ],
    ),
  );
}

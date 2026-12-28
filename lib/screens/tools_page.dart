import '../ui.dart';

import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';
import 'ai_assistant_page.dart';
import 'call_pages.dart';
import 'calendar_page.dart';
import 'help_page.dart';
import 'home_page.dart';
import 'lesson_page.dart';
import 'live_page.dart';
import 'payment_page.dart';
import 'photo_studio.dart';
import 'school_workspace_page.dart';

/// « Outils » du profil : tout ce qui n'est pas dans la barre du bas.
class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key});

  @override
  Widget build(BuildContext context) {
    void go(Widget page) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    Widget school(SchoolView view) => SchoolShortcut(
      view: view,
      onSchool: () => go(const SchoolWorkspacePage()),
    );
    return SpacePage(
      title: 'Outils',
      child: GlowGrid(
        children: [
          for (final (icon, color, title, page)
              in <(IconData, Color, String, Widget)>[
                (
                  Icons.bar_chart_rounded,
                  Nuit.cyan,
                  'Tableau de bord',
                  school(SchoolView.dashboard),
                ),
                (
                  Icons.videocam_rounded,
                  Nuit.rose,
                  'Mes cours',
                  school(SchoolView.courses),
                ),
                (
                  Icons.assignment_rounded,
                  Nuit.orange,
                  'Mes devoirs',
                  school(SchoolView.homework),
                ),
                (
                  Icons.calendar_month_rounded,
                  Nuit.vert,
                  'Calendrier',
                  const CalendarPage(),
                ),
                (
                  Icons.auto_awesome_rounded,
                  Nuit.violet,
                  'Comprendre une matière',
                  const LessonPage(),
                ),
                (
                  Icons.call_rounded,
                  Nuit.rouge,
                  'Appels',
                  const CallLauncherPage(),
                ),
                (
                  Icons.groups_rounded,
                  Nuit.violet,
                  'Mes groupes',
                  const HomePage(section: HomeSection.groups),
                ),
                (
                  Icons.smart_toy_rounded,
                  Nuit.bleu,
                  'Assistant IA',
                  const AiAssistantPage(),
                ),
                (
                  Icons.account_balance_wallet_rounded,
                  Nuit.vert,
                  'Paiement',
                  const PaymentPage(),
                ),
                (
                  Icons.insights_rounded,
                  Nuit.vert,
                  'COLOMBE en direct',
                  const LivePage(),
                ),
                (
                  Icons.photo_filter_rounded,
                  Nuit.rose,
                  'Atelier photo',
                  const SizedBox.shrink(),
                ),
                (Icons.help_rounded, Nuit.orange, 'Aide', const HelpPage()),
              ])
            GlowTile(
              icon: icon,
              color: color,
              title: title,
              onTap: () => title == 'Atelier photo'
                  ? PhotoStudio.retouch(context)
                  : go(page),
            ),
        ],
      ),
    );
  }
}

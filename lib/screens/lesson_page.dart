import 'dart:async';

import '../ui.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/colombe_ai_service.dart';
import '../services/course.dart';
import '../services/lesson.dart';
import '../utils/ui_helpers.dart';
import '../widgets/lesson_drawing.dart';
import '../widgets/nuit.dart';
import 'flash_cards_page.dart';
import 'ai_assistant_page.dart';
import 'course_page.dart';

typedef _Subject = ({IconData icon, String name, List<String> ideas});

const _subjects = <_Subject>[
  (
    icon: Icons.calculate_rounded,
    name: 'Mathématiques',
    ideas: ['Les fractions', 'Le théorème de Pythagore', 'Les équations'],
  ),
  (
    icon: Icons.menu_book_rounded,
    name: 'Français',
    ideas: ['Le participe passé', 'Les figures de style', 'La dissertation'],
  ),
  (
    icon: Icons.bolt_rounded,
    name: 'Physique',
    ideas: ['Le courant électrique', 'Les forces', 'La lumière'],
  ),
  (
    icon: Icons.science_rounded,
    name: 'Chimie',
    ideas: ['Les atomes', 'Acides et bases', 'La réaction chimique'],
  ),
  (
    icon: Icons.biotech_rounded,
    name: 'Biologie',
    ideas: ['La photosynthèse', 'La cellule', 'La circulation du sang'],
  ),
  (
    icon: Icons.account_balance_rounded,
    name: 'Histoire',
    ideas: ['Le royaume Kongo', 'L’indépendance du Congo', 'L’Égypte ancienne'],
  ),
  (
    icon: Icons.public_rounded,
    name: 'Géographie',
    ideas: ['Le fleuve Congo', 'Les climats', 'Le relief de l’Afrique'],
  ),
  (
    icon: Icons.translate_rounded,
    name: 'Langues',
    ideas: [
      'Le présent en anglais',
      'Se présenter en swahili',
      'Les verbes irréguliers',
    ],
  ),
  (
    icon: Icons.computer_rounded,
    name: 'Informatique',
    ideas: ['Comment marche Internet', 'Un algorithme', 'Le système binaire'],
  ),
  (
    icon: Icons.trending_up_rounded,
    name: 'Économie',
    ideas: ['L’offre et la demande', 'Le budget', 'L’inflation'],
  ),
  (
    icon: Icons.volunteer_activism_rounded,
    name: 'Civisme',
    ideas: ['Les droits de l’enfant', 'La démocratie', 'Le respect'],
  ),
  (
    icon: Icons.psychology_rounded,
    name: 'Philosophie',
    ideas: ['La liberté', 'La vérité', 'Socrate'],
  ),
  (
    icon: Icons.memory_rounded,
    name: 'Intelligence artificielle',
    ideas: [
      'Comment apprend une IA',
      'Créer un modèle simple',
      'Bien parler à une IA',
    ],
  ),
  (
    icon: Icons.bar_chart_rounded,
    name: 'Statistiques',
    ideas: ['La moyenne et l’écart', 'Lire un graphique', 'Les probabilités'],
  ),
  (
    icon: Icons.gavel_rounded,
    name: 'Droit',
    ideas: ['Les branches du droit', 'Le contrat', 'Les droits humains'],
  ),
  (
    icon: Icons.receipt_long_rounded,
    name: 'Comptabilité',
    ideas: ['Le bilan', 'Débit et crédit', 'Le compte de résultat'],
  ),
  (
    icon: Icons.storefront_rounded,
    name: 'Entreprise',
    ideas: ['Le plan d’affaires', 'Fixer un prix', 'Trouver des clients'],
  ),
  (
    icon: Icons.health_and_safety_rounded,
    name: 'Santé',
    ideas: ['Le paludisme', 'L’hygiène', 'Le corps humain'],
  ),
  (
    icon: Icons.agriculture_rounded,
    name: 'Agriculture',
    ideas: ['Un sol fertile', 'La rotation des cultures', 'Le compost'],
  ),
  (
    icon: Icons.build_rounded,
    name: 'Mécanique',
    ideas: ['Le moteur à essence', 'Les engrenages', 'L’entretien d’une moto'],
  ),
  (
    icon: Icons.foundation_rounded,
    name: 'Construction',
    ideas: ['Le béton armé', 'Lire un plan', 'L’électricité d’une maison'],
  ),
  (
    icon: Icons.cast_for_education_rounded,
    name: 'Pédagogie',
    ideas: ['Préparer une leçon', 'Évaluer les élèves', 'Motiver une classe'],
  ),
  (
    icon: Icons.palette_rounded,
    name: 'Arts et musique',
    ideas: ['Les couleurs', 'Lire une partition', 'La perspective'],
  ),
  (
    icon: Icons.campaign_rounded,
    name: 'Communication',
    ideas: ['Parler en public', 'Écrire un rapport', 'Négocier'],
  ),
];

const _Subject _other = (
  icon: Icons.travel_explore_rounded,
  name: 'Autre sujet',
  ideas: ['La couture', 'La photographie', 'L’astronomie'],
);

const _levels = [
  'Primaire',
  'Secondaire',
  'Humanités',
  'Université',
  'Professionnel',
];

/// Choisir une matière, puis recevoir une leçon en écrans avec des dessins.
class LessonPage extends StatefulWidget {
  const LessonPage({super.key});

  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> {
  List<Lesson> _saved = const [];
  List<Course> _courses = const [];
  String get _user => supabase.auth.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final saved = await Lesson.saved(_user);
    final courses = await Course.saved(_user);
    if (mounted) {
      setState(() {
        _saved = saved;
        _courses = courses;
      });
    }
  }

  Future<void> _go(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    await _read();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Comprendre', size: 24)),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        const Text(
          'Choisis une matière. COLOMBE IA te l’explique en images, ou te prépare un cours complet, comme à l’université.',
          style: TextStyle(color: Nuit.soft, height: 1.4),
        ),
        const SizedBox(height: 16),
        GlowGrid(
          height: 112,
          children: [
            for (final (i, subject) in _subjects.indexed)
              GlowTile(
                icon: subject.icon,
                color: Nuit.at(i),
                title: subject.name,
                onTap: () => _go(_TopicPage(subject, Nuit.at(i))),
              ),
          ],
        ),
        const SizedBox(height: 12),
        GlowRow(
          icon: _other.icon,
          color: Nuit.cyan,
          title: 'Un autre sujet',
          subtitle: 'Un métier, une science, une passion…',
          onTap: () => _go(const _TopicPage(_other, Nuit.cyan)),
        ),
        GlowRow(
          icon: Icons.style_rounded,
          color: Nuit.orange,
          title: 'Cartes de révision',
          subtitle: 'Question d’un côté, réponse de l’autre',
          onTap: () => _go(const FlashCardsPage()),
        ),
        if (_courses.isNotEmpty) ...[
          const SizedBox(height: 24),
          const GlowTitle('Mes cours', size: 19),
          const SizedBox(height: 6),
          for (final (i, course) in _courses.indexed)
            GlowRow(
              icon: Icons.school_rounded,
              color: Nuit.at(i + 3),
              title: course.title,
              subtitle:
                  '${course.done.length} sur ${course.chapters.length} chapitres',
              onTap: () => _go(CoursePage(course)),
            ),
        ],
        if (_saved.isNotEmpty) ...[
          const SizedBox(height: 24),
          const GlowTitle('Mes leçons', size: 19),
          const SizedBox(height: 6),
          for (final (i, lesson) in _saved.indexed)
            GlowRow(
              icon: Icons.auto_stories_rounded,
              color: Nuit.at(i),
              title: lesson.title,
              subtitle: lesson.subject,
              onTap: () => _go(LessonView(lesson)),
            ),
        ],
      ],
    ),
  );
}

class _TopicPage extends StatefulWidget {
  const _TopicPage(this.subject, this.color);
  final _Subject subject;
  final Color color;

  @override
  State<_TopicPage> createState() => _TopicPageState();
}

class _TopicPageState extends State<_TopicPage> {
  static const _levelKey = 'colombe_lesson_level';
  final _topic = TextEditingController();
  String _level = _levels[1];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      SharedPreferences.getInstance().then((prefs) {
        final level = prefs.getString(_levelKey);
        if (mounted && _levels.contains(level)) {
          setState(() => _level = level!);
        }
      }),
    );
  }

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  /// [complete] : un cours en plusieurs chapitres, sinon une seule leçon.
  Future<void> _start({bool complete = false}) async {
    final topic = _topic.text.trim();
    if (topic.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      unawaited(
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString(_levelKey, _level),
        ),
      );
      if (complete) {
        final course = Course.read(
          widget.subject.name,
          _level,
          await ColombeAiService.plan(
            subject: widget.subject.name,
            topic: topic,
            level: _level,
          ),
        );
        await course.keep(supabase.auth.currentUser?.id ?? '');
        if (!mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => CoursePage(course)),
        );
        return;
      }
      final lesson = Lesson.read(
        widget.subject.name,
        await ColombeAiService.lesson(
          subject: widget.subject.name,
          topic: topic,
          level: _level,
        ),
      );
      await lesson.keep(supabase.auth.currentUser?.id ?? '');
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => LessonView(lesson)),
      );
    } catch (error) {
      if (mounted) {
        showMsg(
          context,
          error is FunctionException && error.status == 429
              ? 'Tu as posé toutes tes questions du jour. Reviens demain.'
              : 'La leçon n’a pas pu être préparée. Vérifie Internet, puis réessaie.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.subject.name)),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Center(
          child: GlowIcon(widget.subject.icon, color: widget.color, size: 92),
        ),
        const SizedBox(height: 18),
        const Text(
          'Que veux-tu comprendre ?',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _topic,
          maxLength: 160,
          enabled: !_busy,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: tr('Exemple : ${widget.subject.ideas.first}'),
            counterText: tr(''),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _start(),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final idea in widget.subject.ideas)
              ActionChip(
                label: Text(idea),
                onPressed: _busy
                    ? null
                    : () => setState(() => _topic.text = idea),
              ),
          ],
        ),
        const SizedBox(height: 22),
        const Text('Mon niveau', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final level in _levels)
              ChoiceChip(
                label: Text(level),
                selected: _level == level,
                onSelected: _busy
                    ? null
                    : (_) => setState(() => _level = level),
              ),
          ],
        ),
        const SizedBox(height: 28),
        EnvolButton(
          label: 'Expliquer en images',
          busy: _busy,
          onPressed: _topic.text.trim().isEmpty ? null : _start,
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy || _topic.text.trim().isEmpty
              ? null
              : () => _start(complete: true),
          icon: const Icon(Icons.school_rounded),
          label: const Text('Cours complet, chapitre par chapitre'),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 14),
            child: Text(
              'COLOMBE prépare ton cours…',
              textAlign: TextAlign.center,
              style: TextStyle(color: Nuit.soft),
            ),
          ),
      ],
    ),
  );
}

/// La leçon : un écran à la fois, puis une question.
class LessonView extends StatefulWidget {
  const LessonView(this.lesson, {super.key});
  final Lesson lesson;

  @override
  State<LessonView> createState() => _LessonViewState();
}

class _LessonViewState extends State<LessonView> {
  final _pages = PageController();
  int _page = 0;
  int? _answer;

  Lesson get _lesson => widget.lesson;
  int get _count => _lesson.screens.length + (_lesson.hasQuestion ? 1 : 0);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) {
    if (page >= _count) {
      // Vrai : la leçon est suivie jusqu'au bout.
      Navigator.pop(context, true);
      return;
    }
    _pages.animateToPage(
      page,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _sheet(List<Widget> children) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        children: children,
      ),
    ),
  );

  Widget _screen(int index) {
    final screen = _lesson.screens[index];
    return _sheet([
      if (index == 0 && _lesson.intro.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text.user(
            _lesson.intro,
            style: const TextStyle(color: Nuit.aqua, fontSize: 16, height: 1.4),
          ),
        ),
      Text.user(
        screen.title,
        style: const TextStyle(
          fontSize: 27,
          height: 1.15,
          letterSpacing: -.6,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 10),
      Text.user(screen.text, style: const TextStyle(fontSize: 17, height: 1.5)),
      const SizedBox(height: 22),
      LessonDrawing(screen),
    ]);
  }

  Widget _question() => _sheet([
    const Text(
      'À toi !',
      style: TextStyle(
        color: Nuit.aqua,
        fontSize: 16,
        fontWeight: FontWeight.w800,
      ),
    ),
    const SizedBox(height: 6),
    Text.user(
      _lesson.ask,
      style: const TextStyle(
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w800,
      ),
    ),
    const SizedBox(height: 18),
    for (final (i, choice) in _lesson.choices.indexed)
      GlowCard(
        color: _answer != null && i == _lesson.right ? Nuit.vert : Nuit.rouge,
        selected: _answer != null && (i == _lesson.right || i == _answer),
        onTap: _answer != null ? null : () => setState(() => _answer = i),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Text.user(
                choice,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (_answer != null && i == _lesson.right)
              const Icon(Icons.check_circle_rounded, color: Nuit.vert)
            else if (_answer == i)
              const Icon(Icons.cancel_rounded, color: Nuit.rouge),
          ],
        ),
      ),
    if (_answer != null) ...[
      const SizedBox(height: 14),
      Text(
        _answer == _lesson.right ? 'Bravo, c’est juste !' : 'Pas encore.',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      Text.user(
        _lesson.why,
        style: const TextStyle(fontSize: 16, height: 1.45),
      ),
      const SizedBox(height: 18),
      OutlinedButton.icon(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => AiAssistantPage(
              question:
                  'Je viens de suivre une leçon : ${_lesson.title} (${_lesson.subject}). Pose-moi une question pour vérifier que j’ai compris.',
            ),
          ),
        ),
        icon: const Icon(Icons.forum_rounded),
        label: const Text('Continuer avec COLOMBE IA'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => AiAssistantPage(
              question:
                  'Cherche en ligne des vidéos et des cours gratuits : ${_lesson.title} (${_lesson.subject})',
            ),
          ),
        ),
        icon: const Icon(Icons.travel_explore_rounded),
        label: const Text('Vidéos et cours sur Internet'),
      ),
    ],
  ]);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text.user(_lesson.title)),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: Row(
              children: [
                for (var i = 0; i < _count; i++)
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        color: i <= _page ? Nuit.aqua : Nuit.raised,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _count,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (_, i) =>
                  i < _lesson.screens.length ? _screen(i) : _question(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
            child: Row(
              children: [
                IconButton(
                  tooltip: tr('Écran précédent'),
                  onPressed: _page == 0 ? null : () => _go(_page - 1),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: EnvolButton(
                    label: _page + 1 == _count ? 'Terminer' : 'Suivant',
                    onPressed: () => _go(_page + 1),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Text(
              'Préparé par une intelligence artificielle : vérifie avec ton cours.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: Nuit.soft),
            ),
          ),
        ],
      ),
    ),
  );
}

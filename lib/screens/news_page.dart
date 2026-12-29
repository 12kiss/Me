import '../services/calendar.dart';
import '../services/campus.dart';
import '../services/school_work.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show newSchoolId;

String _t(Object? value) => value?.toString() ?? '';

/// Tout ce que l'école a publié, à relire quand on veut.
class NewsPage extends StatefulWidget {
  const NewsPage({
    super.key,
    required this.campus,
    required this.work,
    required this.onItem,
    this.plans = false,
    this.classes,
  });
  final Campus campus;
  final SchoolWork work;
  final Future<void> Function(Line item) onItem;

  /// Peut écrire dans l'agenda de l'école.
  final bool plans;

  /// Seulement ces classes, pour un parent qui regarde un enfant.
  final Set<String>? classes;

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> with SchoolReads {
  List<Line> _items = [], _events = [];
  Map<String, String> _names = {};
  int _part = 0;

  @override
  Future<void> read() async {
    final all = await Future.wait([
      widget.campus.published(),
      widget.work.events(),
      widget.campus.rows('school_classes'),
      widget.campus.rows('school_subjects'),
    ]);
    _items = [
      for (final i in all[0])
        if (widget.classes == null ||
            i['class_id'] == null ||
            widget.classes!.contains(i['class_id']))
          i,
    ];
    _events = all[1];
    _names = {
      for (final r in [...all[2], ...all[3]]) _t(r['id']): _t(r['name']),
    };
  }

  Future<void> _plan([Line? event]) async {
    final data = await schoolForm(
      context,
      event == null ? 'Date de l’école' : 'Modifier la date',
      [
        SchoolField('title', 'Titre', initial: _t(event?['title'])),
        SchoolField(
          'description',
          'Détails',
          optional: true,
          lines: 4,
          initial: _t(event?['description']),
        ),
        const SchoolField('starts', 'Début', kind: FieldKind.moment),
        const SchoolField('ends', 'Fin', kind: FieldKind.moment),
      ],
    );
    if (data == null) return;
    final done = await act(
      () => widget.work.saveEvent(
        _t(event?['id'] ?? newSchoolId()),
        data['title']!,
        data['description']!,
        data['starts']!,
        data['ends']!,
      ),
    );
    if (done) CalendarService.changes.value++;
  }

  Future<void> _event(Line e) async {
    final what = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text.user(_t(e['title'])),
        content: Text.user(
          _t(e['description']).isEmpty ? _when(e) : _t(e['description']),
        ),
        actions: [
          if (widget.plans) ...[
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('Supprimer'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'edit'),
              child: const Text('Modifier'),
            ),
          ],
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
    if (what == 'edit') await _plan(e);
    if (what == 'delete' &&
        mounted &&
        await sure('Supprimer cette date ?', 'Elle quitte tous les agendas.')) {
      await act(() => widget.work.deleteEvent(_t(e['id'])));
      CalendarService.changes.value++;
    }
  }

  String _when(Line e) {
    final at = DateTime.tryParse(_t(e['starts_at']))?.toLocal();
    return at == null ? '' : '${dayLabel(at)} · ${hourLabel(at)}';
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Fil de l’école',
    child: state(() {
      final news = _items.where((i) => i['kind'] == 'announcement').toList();
      final docs = _items.where((i) => i['kind'] != 'announcement').toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, label) in [
                '${tr('Annonces')} ${news.length}',
                '${tr('Leçons et documents')} ${docs.length}',
                '${tr('Agenda')} ${_events.length}',
              ].indexed)
                ChoiceChip(
                  label: Text.user(label),
                  selected: _part == i,
                  onSelected: (_) => setState(() => _part = i),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_part == 2) ...[
            if (widget.plans)
              EnvolButton(label: 'Ajouter une date', onPressed: _plan),
            const SizedBox(height: 6),
            if (_events.isEmpty)
              const SchoolEmpty(
                Icons.event_rounded,
                'Aucune date à venir',
                'Réunions, examens et fêtes de l’école arrivent ici.',
              ),
            for (final e in _events)
              GlowRow(
                icon: Icons.event_rounded,
                color: Nuit.vert,
                title: _t(e['title']),
                subtitle: _when(e),
                onTap: () => _event(e),
              ),
          ] else ...[
            if ((_part == 0 ? news : docs).isEmpty)
              SchoolEmpty(
                _part == 0 ? Icons.campaign_rounded : Icons.folder_rounded,
                'Rien pour le moment',
                'Ce que l’école publie reste ici pour toujours.',
              ),
            for (final i in _part == 0 ? news : docs)
              GlowRow(
                icon: switch (i['kind']) {
                  'announcement' => Icons.campaign_rounded,
                  'lesson' => Icons.menu_book_rounded,
                  _ => Icons.description_rounded,
                },
                color: Nuit.of(_t(i['title'])),
                title: _t(i['title']),
                subtitle: [
                  if (DateTime.tryParse(_t(i['created_at']))?.toLocal()
                      case final at?)
                    dayLabel(at),
                  ?_names[i['subject_id']],
                  _names[i['class_id']] ?? tr('Toute l’école'),
                ].join(' · '),
                onTap: () async {
                  await widget.onItem(i);
                  if (mounted) await load();
                },
              ),
          ],
        ],
      );
    }),
  );
}

/// Les bonnes personnes pour un enfant : ses professeurs, puis la direction.
class SchoolContactsPage extends StatefulWidget {
  const SchoolContactsPage({
    super.key,
    required this.work,
    required this.student,
    required this.onWrite,
    required this.roles,
  });
  final SchoolWork work;
  final String student;
  final void Function(String user, String name) onWrite;
  final Map<String, String> roles;

  @override
  State<SchoolContactsPage> createState() => _SchoolContactsPageState();
}

class _SchoolContactsPageState extends State<SchoolContactsPage>
    with SchoolReads {
  List<Line> _people = [];

  @override
  Future<void> read() async =>
      _people = await widget.work.contacts(widget.student);

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Écrire à l’école',
    child: state(
      () => Column(
        children: [
          if (_people.isEmpty)
            const SchoolEmpty(
              Icons.forum_rounded,
              'Personne à joindre',
              'L’école n’a pas encore choisi les professeurs de cette classe.',
            ),
          for (final p in _people)
            GlowRow(
              icon: p['subjects'] == null
                  ? Icons.workspace_premium_rounded
                  : Icons.co_present_rounded,
              color: Nuit.of(_t(p['name'])),
              title: _t(p['name']),
              subtitle: [
                if (p['head'] == true) tr('Titulaire'),
                _t(p['subjects']).isEmpty
                    ? tr(widget.roles[p['role']] ?? '')
                    : _t(p['subjects']),
              ].join(' · '),
              onTap: () => widget.onWrite(_t(p['id']), _t(p['name'])),
            ),
        ],
      ),
    ),
  );
}

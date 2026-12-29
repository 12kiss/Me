import 'dart:async';

import '../ui.dart';

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:url_launcher/url_launcher.dart';

import '../services/calendar.dart';
import '../services/campus.dart';
import '../services/notice_service.dart';
import '../services/live_class.dart';
import '../services/media_service.dart';
import '../services/registry.dart';
import '../services/university.dart';
import '../widgets/lesson_audio.dart';
import '../widgets/media_content.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'forum_page.dart';
import 'live_room_page.dart';
import 'quiz_pages.dart';
import 'replay_page.dart';
import 'university_page.dart';
import 'school_wizard_page.dart' show shownDay;

String _t(Object? value) => value?.toString() ?? '';

/// Une barre d'une seule couleur, avec le nombre écrit à côté.
class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.done, required this.all});
  final int done, all;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            value: all == 0 ? 0 : done / all,
            minHeight: 8,
            color: Nuit.vert,
            backgroundColor: Nuit.raised,
          ),
        ),
      ),
      const SizedBox(width: 10),
      Text.user(
        '$done / $all',
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

/// Les cours de l'établissement, rangés par faculté.
class CampusPage extends StatefulWidget {
  const CampusPage({
    super.key,
    required this.campus,
    required this.role,
    this.onItem,
  });
  final Campus campus;
  final String role;

  /// Ouvre un devoir avec les outils de l'espace École.
  final Future<void> Function(Line item)? onItem;

  @override
  State<CampusPage> createState() => _CampusPageState();
}

class _CampusPageState extends State<CampusPage> with SchoolReads {
  List<Line> _courses = [], _classes = [], _subjects = [], _faculties = [];

  bool get _admin => widget.role == 'admin';
  bool get _staff =>
      _admin || widget.role == 'teacher' || widget.role == 'prefect';

  @override
  Future<void> read() async {
    final all = await Future.wait([
      widget.campus.courses(),
      widget.campus.rows('school_classes'),
      widget.campus.rows('school_subjects'),
      widget.campus.rows('school_faculties'),
    ]);
    _courses = all[0];
    _classes = all[1];
    _subjects = all[2];
    _faculties = all[3];
  }

  Map<String, String> _names(List<Line> rows) => {
    for (final r in rows) _t(r['id']): _t(r['name']),
  };

  Future<void> _create() async {
    final data = await schoolForm(context, 'Créer un cours', [
      const SchoolField('title', 'Titre du cours'),
      SchoolField('class_id', 'Classe', options: _names(_classes)),
      SchoolField('subject_id', 'Matière', options: _names(_subjects)),
      const SchoolField(
        'credits',
        'Crédits (facultatif)',
        optional: true,
        kind: FieldKind.number,
      ),
      const SchoolField('about', 'Présentation', optional: true, lines: 6),
    ]);
    if (data == null) return;
    await act(
      () => widget.campus.add('school_courses', {
        ...data,
        'credits': num.tryParse(data['credits'] ?? ''),
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final classes = {for (final c in _classes) _t(c['id']): c};
    final subjects = _names(_subjects);
    final groups = <String, List<Line>>{};
    for (final course in _courses) {
      final faculty = _t(classes[_t(course['class_id'])]?['faculty_id']);
      (groups[faculty] ??= []).add(course);
    }
    final names = _names(_faculties);
    final order = groups.keys.toList()
      ..sort(
        (a, b) => a.isEmpty
            ? 1
            : b.isEmpty
            ? -1
            : _t(names[a]).compareTo(_t(names[b])),
      );
    final all = _courses.fold<int>(0, (n, c) => n + (c['lessons'] as int));
    final done = _courses.fold<int>(0, (n, c) => n + (c['done'] as int));
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Cours et modules'),
        actions: [
          if (_staff && !loading && !failed)
            IconButton(
              tooltip: tr('Créer un cours'),
              onPressed: _create,
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
      body: SpaceBody(
        child: state(
          () => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.role == 'student' && all > 0) ...[
                GlowCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Ma progression',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ProgressLine(done: done, all: all),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (!_admin)
                GlowRow(
                  icon: Icons.local_library_rounded,
                  color: Nuit.bleu,
                  title: 'Bibliothèque',
                  subtitle: 'Livres et documents',
                  onTap: () =>
                      go(LibraryPage(campus: widget.campus, role: widget.role)),
                )
              else
                GlowGrid(
                  children: [
                    GlowTile(
                      icon: Icons.local_library_rounded,
                      color: Nuit.bleu,
                      title: 'Bibliothèque',
                      subtitle: 'Livres et documents',
                      onTap: () => go(
                        LibraryPage(campus: widget.campus, role: widget.role),
                      ),
                    ),
                    GlowTile(
                      icon: Icons.account_balance_rounded,
                      color: Nuit.violet,
                      title: 'Facultés',
                      subtitle: 'Et leurs classes',
                      onTap: () => go(FacultiesPage(campus: widget.campus)),
                    ),
                    GlowTile(
                      icon: Icons.admin_panel_settings_rounded,
                      color: Nuit.orange,
                      title: 'Permissions',
                      subtitle: 'Qui peut faire quoi',
                      onTap: () => go(PermissionsPage(campus: widget.campus)),
                    ),
                    GlowTile(
                      icon: Icons.history_edu_rounded,
                      color: Nuit.vert,
                      title: 'Journal',
                      subtitle: 'Actions sensibles',
                      onTap: () => go(JournalPage(campus: widget.campus)),
                    ),
                  ],
                ),
              const SizedBox(height: 16),
              if (_courses.isEmpty)
                SchoolEmpty(
                  Icons.menu_book_rounded,
                  'Aucun cours pour le moment',
                  _staff
                      ? 'Touchez + en haut pour créer le premier cours.'
                      : 'Les cours publiés par tes professeurs arrivent ici.',
                ),
              for (final key in order) ...[
                if (order.length > 1 || key.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: key.isEmpty
                        ? const Text(
                            'Autres cours',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        : Text.user(
                            _t(names[key]),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                for (final course in groups[key]!)
                  _CourseCard(
                    course: course,
                    line: [
                      _t(classes[_t(course['class_id'])]?['name']),
                      _t(subjects[_t(course['subject_id'])]),
                      if (course['credits'] != null)
                        '${course['credits']} ${tr('crédits')}',
                    ].where((x) => x.isNotEmpty).join(' · '),
                    student: widget.role == 'student',
                    onTap: () => go(
                      CampusCoursePage(
                        campus: widget.campus,
                        role: widget.role,
                        course: course,
                        onItem: widget.onItem,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({
    required this.course,
    required this.line,
    required this.student,
    required this.onTap,
  });
  final Line course;
  final String line;
  final bool student;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unread = course['unread'] as int;
    final lessons = course['lessons'] as int;
    return GlowCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlowIcon(
                Icons.menu_book_rounded,
                color: Nuit.of(_t(course['title'])),
                size: 42,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.user(
                      _t(course['title']),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text.user(line, style: const TextStyle(color: Nuit.soft)),
                  ],
                ),
              ),
              if (course['published'] != true)
                const Text('Brouillon', style: TextStyle(color: Nuit.attention))
              else if (unread > 0)
                Badge(
                  label: Text.user(unread > 98 ? '99' : '$unread'),
                  child: const Icon(Icons.forum_rounded, color: Nuit.soft),
                ),
            ],
          ),
          if (student && lessons > 0) ...[
            const SizedBox(height: 12),
            ProgressLine(done: course['done'] as int, all: lessons),
          ],
        ],
      ),
    );
  }
}

enum _Part { lessons, documents, live, homework, forum, channel, follow }

/// Un cours : ses modules, ses devoirs, son canal et le suivi.
class CampusCoursePage extends StatefulWidget {
  const CampusCoursePage({
    super.key,
    required this.campus,
    required this.role,
    required this.course,
    this.onItem,
  });
  final Campus campus;
  final String role;
  final Line course;
  final Future<void> Function(Line item)? onItem;

  @override
  State<CampusCoursePage> createState() => _CampusCoursePageState();
}

class _CampusCoursePageState extends State<CampusCoursePage> with SchoolReads {
  late Line _course = widget.course;
  List<Line> _modules = [],
      _homework = [],
      _documents = [],
      _people = [],
      _lives = [];
  _Part _part = _Part.lessons;

  String get _id => _t(_course['id']);
  bool get _staff =>
      const {'admin', 'teacher', 'prefect'}.contains(widget.role);
  bool get _student => widget.role == 'student';

  @override
  Future<void> read() async {
    final all = await Future.wait([
      widget.campus.modules(_id),
      widget.campus.homework(_id),
      widget.campus.lives(_id),
      if (widget.role != 'parent') widget.campus.people(_id),
    ]);
    _modules = all[0];
    _homework = all[1].where((i) => !_isDocument(i)).toList();
    _documents = all[1].where(_isDocument).toList();
    _lives = all[2];
    if (all.length > 3) _people = all[3];
  }

  static bool _isDocument(Line item) =>
      item['kind'] == 'lesson' || item['kind'] == 'resource';

  List<Line> _lessons(Line module) =>
      List<Line>.from(module['school_lessons'] as List);

  List<Line> get _published => [
    for (final m in _modules)
      for (final l in _lessons(m))
        if (l['published'] == true) l,
  ];

  bool _done(Line lesson, String who) =>
      (lesson['school_lesson_progress'] as List).any(
        (p) => p['student_id'] == who,
      );

  Future<void> _addModule() async {
    final data = await schoolForm(context, 'Ajouter un module', const [
      SchoolField('title', 'Titre du module'),
    ]);
    if (data == null) return;
    await act(
      () => widget.campus.add('school_modules', {
        ...data,
        'course_id': _id,
        'position': _modules.isEmpty
            ? 0
            : (_modules.last['position'] as int) + 1,
      }),
    );
  }

  static List<SchoolField> _lessonFields([Line lesson = const {}]) => [
    SchoolField('title', 'Titre de la leçon', initial: _t(lesson['title'])),
    SchoolField(
      'body',
      'Contenu de la leçon',
      optional: true,
      lines: 12,
      initial: _t(lesson['body']),
    ),
    SchoolField(
      'resource_url',
      'Lien vidéo ou page (https://)',
      optional: true,
      initial: _t(lesson['resource_url']),
    ),
    SchoolField(
      'minutes',
      'Durée en minutes',
      optional: true,
      kind: FieldKind.number,
      initial: _t(lesson['minutes']),
    ),
    SchoolField(
      'published',
      'Publication',
      options: const {'false': 'Brouillon', 'true': 'Publié'},
      initial: _t(lesson['published'] ?? false),
    ),
  ];

  static Line _lessonValues(Map<String, String> data) => {
    'title': data['title'],
    'body': data['body'],
    'resource_url': data['resource_url']!.isEmpty ? null : data['resource_url'],
    'minutes': num.tryParse(data['minutes']!)?.round(),
    'published': data['published'] == 'true',
  };

  Future<void> _addLesson(Line module) async {
    final data = await schoolForm(
      context,
      'Ajouter une leçon',
      _lessonFields(),
    );
    if (data == null) return;
    final before = _lessons(module);
    await act(
      () => widget.campus.add('school_lessons', {
        ..._lessonValues(data),
        'module_id': module['id'],
        'position': before.isEmpty ? 0 : (before.last['position'] as int) + 1,
      }),
    );
  }

  void _addQuiz() => go(
    QuizEditorPage(
      classes: [
        {
          'id': _course['class_id'],
          'name': '',
          'subjects': [
            {'id': _course['subject_id'], 'name': _course['title']},
          ],
        },
      ],
    ),
  );

  Future<void> _addHomework() async {
    final data = await schoolForm(context, 'Donner un devoir', const [
      SchoolField('title', 'Titre'),
      SchoolField('body', 'Consigne', optional: true, lines: 8),
      SchoolField(
        'due_at',
        'À rendre pour',
        optional: true,
        kind: FieldKind.moment,
      ),
      SchoolField(
        'max_points',
        'Barème du devoir (ex. 20)',
        kind: FieldKind.number,
        initial: '20',
      ),
      SchoolField(
        'max_attempts',
        'Nombre de remises (vide = sans limite)',
        optional: true,
        kind: FieldKind.number,
      ),
      SchoolField(
        'published',
        'Publication',
        options: {'false': 'Brouillon', 'true': 'Publié'},
        initial: 'true',
      ),
    ]);
    if (data == null) return;
    final ok = await act(
      () => widget.campus.add('school_items', {
        'kind': 'assignment',
        'course_id': _id,
        'class_id': _course['class_id'],
        'subject_id': _course['subject_id'],
        'created_by': widget.campus.me,
        'title': data['title'],
        'body': data['body'],
        'due_at': data['due_at']!.isEmpty ? null : data['due_at'],
        'max_points': num.parse(data['max_points']!),
        'max_attempts': num.tryParse(data['max_attempts']!)?.round(),
        'published': data['published'] == 'true',
      }),
    );
    if (ok) CalendarService.changes.value++;
  }

  Future<void> _publish() async {
    final next = _course['published'] != true;
    if (await act(
          () =>
              widget.campus.change('school_courses', _id, {'published': next}),
        ) &&
        mounted) {
      setState(() => _course = {..._course, 'published': next});
    }
  }

  Future<void> _openLesson(Line lesson) async {
    final all = [for (final m in _modules) ..._lessons(m)];
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CampusLessonPage(
          campus: widget.campus,
          lessons: all,
          index: all.indexWhere((l) => l['id'] == lesson['id']),
          student: _student,
          edit: _staff
              ? (l) async {
                  final data = await schoolForm(
                    context,
                    'Modifier la leçon',
                    _lessonFields(l),
                  );
                  if (data == null) return null;
                  final values = _lessonValues(data);
                  final ok = await act(
                    () => widget.campus.change(
                      'school_lessons',
                      _t(l['id']),
                      values,
                    ),
                  );
                  return ok ? {...l, ...values} : null;
                }
              : null,
        ),
      ),
    );
    if (mounted) await load();
  }

  Line? get _running => _lives
      .where((l) => l['started_at'] != null && l['ended_at'] == null)
      .firstOrNull;

  Future<void> _enter(String session, String title) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LiveRoomPage(
          campus: widget.campus,
          session: session,
          title: title,
          room: LiveKitClass(),
        ),
      ),
    );
    if (mounted) await load();
  }

  Future<void> _newLive({required bool later}) async {
    final data = await schoolForm(
      context,
      later ? 'Programmer un direct' : 'Commencer un direct',
      [
        const SchoolField('title', 'Sujet du cours'),
        if (later)
          const SchoolField('starts_at', 'Quand', kind: FieldKind.moment)
        else
          const SchoolField(
            'door',
            'Entrée',
            options: {
              'open': 'La classe entre directement',
              'wait': 'Salle d’attente : je fais entrer chacun',
            },
            initial: 'open',
          ),
      ],
    );
    if (data == null) return;
    String? session;
    await act(
      () async => session = await widget.campus.openLive(
        _id,
        data['title']!,
        data['starts_at'],
      ),
    );
    if (!later && session != null && mounted) {
      if (data['door'] == 'wait') {
        await act(() => widget.campus.waiting(session!, true));
      }
      if (!mounted) return;
      await _enter(session!, data['title']!);
    }
  }

  Widget _joinCard(Line live) => GlowCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const GlowIcon(Icons.sensors_rounded, color: Nuit.rouge, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'En direct maintenant',
                    style: TextStyle(
                      color: Nuit.alerte,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text.user(
                    _t(live['title']),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        EnvolButton(
          label: 'Entrer dans le cours',
          onPressed: () => _enter(_t(live['id']), _t(live['title'])),
        ),
      ],
    ),
  );

  Widget _liveView() {
    final running = _running;
    final others = _lives.where((l) => l['id'] != running?['id']).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (running != null) _joinCard(running),
        if (_lives.isEmpty)
          SchoolEmpty(
            Icons.sensors_rounded,
            'Aucun direct pour le moment',
            _staff
                ? 'Votre classe reçoit une notification quand vous commencez.'
                : 'Quand ton professeur commence, tu reçois une notification.',
          ),
        for (final live in others)
          GlowRow(
            icon: live['ended_at'] != null
                ? Icons.history_rounded
                : Icons.event_rounded,
            color: live['ended_at'] != null ? Nuit.bleu : Nuit.orange,
            title: _t(live['title']),
            subtitle: [
              if (DateTime.tryParse(_t(live['starts_at']))?.toLocal()
                  case final at?)
                '${shownDay(at)}, ${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')}',
              tr(live['ended_at'] != null ? 'Terminé' : 'Prévu'),
              if (live['replay_at'] != null) tr('Replay'),
            ].join(' · '),
            onTap: live['ended_at'] != null
                ? () => go(
                    ReplayPage(
                      campus: widget.campus,
                      live: live,
                      staff: _staff,
                    ),
                  )
                : !_staff
                ? null
                : () async {
                    if (await act(
                          () => widget.campus.startLive(_t(live['id'])),
                        ) &&
                        mounted) {
                      await _enter(_t(live['id']), _t(live['title']));
                    }
                  },
          ),
        if (_staff && _course['published'] != true)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'Publiez d’abord le cours : la classe pourra entrer.',
              style: TextStyle(color: Nuit.soft),
            ),
          )
        else if (_staff)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (running == null)
                  FilledButton.icon(
                    onPressed: () => _newLive(later: false),
                    icon: const Icon(Icons.sensors_rounded),
                    label: const Text('Commencer un direct'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _newLive(later: true),
                  icon: const Icon(Icons.event_rounded),
                  label: const Text('Programmer'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _lessonsView() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_running case final live? when widget.role != 'parent')
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _joinCard(live),
        ),
      if (_t(_course['about']).isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text.user(_t(_course['about'])),
        ),
      if (_student && _published.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ProgressLine(
            done: _published.where((l) => _done(l, widget.campus.me)).length,
            all: _published.length,
          ),
        ),
      if (_modules.isEmpty)
        SchoolEmpty(
          Icons.view_module_rounded,
          'Aucun module pour le moment',
          _staff
              ? 'Un module regroupe les leçons d’un même thème.'
              : 'Ton professeur prépare les premières leçons.',
        ),
      for (final (index, module) in _modules.indexed)
        GlowCard(
          child: ExpansionTile(
            initiallyExpanded: true,
            backgroundColor: Colors.transparent,
            collapsedBackgroundColor: Colors.transparent,
            shape: const Border(),
            title: Text.user(
              '${index + 1}. ${module['title']}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            children: [
              for (final lesson in _lessons(module))
                ListTile(
                  leading: Icon(
                    _student && _done(lesson, widget.campus.me)
                        ? Icons.check_circle_rounded
                        : lesson['resource_url'] != null
                        ? Icons.play_circle_outline_rounded
                        : Icons.article_outlined,
                    color: _student && _done(lesson, widget.campus.me)
                        ? Nuit.bon
                        : Nuit.soft,
                  ),
                  title: Text.user(_t(lesson['title'])),
                  subtitle: lesson['published'] != true
                      ? const Text(
                          'Brouillon',
                          style: TextStyle(color: Nuit.attention),
                        )
                      : lesson['minutes'] == null
                      ? null
                      : Text.user('${lesson['minutes']} min'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _openLesson(lesson),
                ),
              if (_staff)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    children: [
                      TextButton.icon(
                        onPressed: () => _addLesson(module),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Ajouter une leçon'),
                      ),
                      TextButton(
                        onPressed: () async {
                          if (await sure(
                            'Supprimer ce module ?',
                            'Ses leçons et leur progression seront effacées.',
                          )) {
                            await act(
                              () => widget.campus.remove(
                                'school_modules',
                                _t(module['id']),
                              ),
                            );
                          }
                        },
                        child: const Text('Supprimer'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      if (_staff)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: FilledButton.icon(
            onPressed: _addModule,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Ajouter un module'),
          ),
        ),
    ],
  );

  /// Ce que le professeur a publié avec « Programmer » : tout est dans le cours.
  Widget _documentsView() => Column(
    children: [
      for (final item in _documents)
        GlowRow(
          icon: item['kind'] == 'lesson'
              ? Icons.menu_book_rounded
              : Icons.description_rounded,
          color: Nuit.bleu,
          title: _t(item['title']),
          subtitle: item['published'] == true ? null : 'Brouillon',
          onTap: widget.onItem == null ? null : () => widget.onItem!(item),
        ),
    ],
  );

  Widget _homeworkView() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_homework.isEmpty)
        const SchoolEmpty(
          Icons.assignment_rounded,
          'Aucun devoir dans ce cours',
          'Les devoirs donnés ici arrivent aussi dans le calendrier.',
        ),
      for (final item in _homework)
        GlowCard(
          onTap: widget.onItem == null
              ? null
              : () async {
                  await widget.onItem!(item);
                  if (mounted) await load();
                },
          child: ListTile(
            leading: GlowIcon(
              item['quiz'] == true
                  ? Icons.quiz_rounded
                  : Icons.assignment_rounded,
              color: item['quiz'] == true ? Nuit.violet : Nuit.orange,
              size: 42,
            ),
            title: Text.user(_t(item['title'])),
            subtitle: Text.user(
              [
                if (item['published'] != true) tr('Brouillon'),
                if (DateTime.tryParse(_t(item['due_at'])) case final day?)
                  '${tr('À rendre pour')} ${shownDay(day.toLocal())}',
                if (item['max_attempts'] != null)
                  '${tr('Remises possibles')} : ${item['max_attempts']}',
              ].join(' · '),
            ),
          ),
        ),
      if (_staff)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: FilledButton.icon(
            onPressed: _addHomework,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Donner un devoir'),
          ),
        ),
      if (_staff)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: OutlinedButton.icon(
            onPressed: _addQuiz,
            icon: const Icon(Icons.quiz_rounded),
            label: const Text('Créer un quiz'),
          ),
        ),
    ],
  );

  Widget _followView() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      GlowRow(
        icon: Icons.app_registration_rounded,
        color: Nuit.cyan,
        title: 'Inscriptions et crédits',
        subtitle: 'Autres promotions, note finale, relevé',
        onTap: () => go(
          CourseDeskPage(
            university: University(widget.campus.school),
            course: _id,
            title: _t(_course['title']),
          ),
        ),
      ),
      _progressView(),
    ],
  );

  Widget _progressView() {
    final lessons = _published;
    final students = _people.where((p) => p['role'] == 'student').toList();
    if (students.isEmpty) {
      return const SchoolEmpty(
        Icons.insights_rounded,
        'Aucun étudiant inscrit',
        'Inscrivez des étudiants dans la classe de ce cours.',
      );
    }
    return Column(
      children: [
        for (final person in students)
          GlowCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.user(
                  _t(person['name']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                ProgressLine(
                  done: lessons.where((l) => _done(l, _t(person['id']))).length,
                  all: lessons.length,
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final parts = {
      _Part.lessons: 'Leçons',
      if (_documents.isNotEmpty) _Part.documents: 'Documents',
      if (widget.role != 'parent') _Part.live: 'Direct',
      _Part.homework: 'Devoirs',
      if (widget.role != 'parent' && _course['published'] == true)
        _Part.forum: 'Questions',
      if (widget.role != 'parent') _Part.channel: 'Canal',
      if (_staff) _Part.follow: 'Suivi',
    };
    final tabs = SizedBox(
      height: 52,
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: sideRoom(context, most: 828),
          vertical: 6,
        ),
        child: Row(
          children: [
            for (final entry in parts.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(entry.value),
                  selected: _part == entry.key,
                  onSelected: (_) => setState(() => _part = entry.key),
                ),
              ),
          ],
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text.user(_t(_course['title'])),
        actions: [
          if (_staff)
            TextButton(
              onPressed: _publish,
              child: Text(_course['published'] == true ? 'Retirer' : 'Publier'),
            ),
        ],
      ),
      body: Column(
        children: [
          tabs,
          Expanded(
            child: _part == _Part.channel
                ? _course['published'] == true
                      ? CourseChannel(
                          campus: widget.campus,
                          course: _id,
                          people: _people,
                        )
                      : const SpaceBody(
                          child: SchoolEmpty(
                            Icons.forum_rounded,
                            'Le canal s’ouvre avec le cours',
                            'Publiez le cours : la classe pourra écrire ici.',
                          ),
                        )
                : SpaceBody(
                    child: state(
                      () => switch (_part) {
                        _Part.live => _liveView(),
                        _Part.homework => _homeworkView(),
                        _Part.documents => _documentsView(),
                        _Part.forum => ForumView(
                          campus: widget.campus,
                          course: _id,
                        ),
                        _Part.follow => _followView(),
                        _ => _lessonsView(),
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Une leçon à lire, puis à marquer comme terminée.
class CampusLessonPage extends StatefulWidget {
  const CampusLessonPage({
    super.key,
    required this.campus,
    required this.lessons,
    required this.index,
    required this.student,
    this.edit,
  });
  final Campus campus;
  final List<Line> lessons;
  final int index;
  final bool student;
  final Future<Line?> Function(Line lesson)? edit;

  @override
  State<CampusLessonPage> createState() => _CampusLessonPageState();
}

class _CampusLessonPageState extends State<CampusLessonPage> {
  late final _lessons = [...widget.lessons];
  late int _index = widget.index;
  late final _done = <String>{
    for (final l in widget.lessons)
      if ((l['school_lesson_progress'] as List).any(
        (p) => p['student_id'] == widget.campus.me,
      ))
        _t(l['id']),
  };
  bool _busy = false;

  Line get _lesson => _lessons[_index];
  bool _recording = false;

  Future<String> _soundPath(String extension) async {
    if (kIsWeb) return '';
    final file = await MediaStore.file('lecon', extension);
    await file!.parent.create(recursive: true);
    return file.path;
  }

  Future<void> _sound(
    String name,
    Uint8List bytes,
    String type,
    int? duration,
  ) => _try(() async {
    final id = _t(_lesson['id']), old = _lesson['audio_path'];
    final path = await widget.campus.upload(id, name, bytes, type);
    final values = {
      'audio_path': path,
      'audio_ms': duration,
      'audio_size': bytes.length,
    };
    try {
      await widget.campus.change('school_lessons', id, values);
    } catch (_) {
      await widget.campus.discard(path);
      rethrow;
    }
    if (old != null) await widget.campus.discard(_t(old));
    _lessons[_index] = {..._lesson, ...values};
  });

  Future<void> _addSound() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (key, icon, label) in [
              ('record', Icons.mic_rounded, 'Enregistrer ma voix (20 min)'),
              ('file', Icons.audio_file_rounded, 'Choisir un fichier audio'),
              if (_lesson['audio_path'] != null)
                ('remove', Icons.delete_outline_rounded, 'Retirer l’audio'),
            ])
              ListTile(
                leading: Icon(icon, color: Nuit.aqua),
                title: Text(label),
                onTap: () => Navigator.pop(context, key),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'record') return setState(() => _recording = true);
    if (choice == 'remove') {
      return _try(() async {
        final old = _t(_lesson['audio_path']);
        const none = {'audio_path': null, 'audio_ms': null, 'audio_size': null};
        await widget.campus.change('school_lessons', _t(_lesson['id']), none);
        await widget.campus.discard(old);
        _lessons[_index] = {..._lesson, ...none};
      });
    }
    ({String name, Uint8List bytes, String type})? file;
    await _try(() async => file = await Campus.pick(Campus.audioTypes));
    if (file != null) {
      await _sound(file!.name, file!.bytes, file!.type, null);
    }
  }

  Future<void> _try(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(error))));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _toggle() => _try(() async {
    final id = _t(_lesson['id']);
    final now = !_done.contains(id);
    await widget.campus.done(id, now);
    now ? _done.add(id) : _done.remove(id);
  });

  @override
  Widget build(BuildContext context) {
    final done = _done.contains(_t(_lesson['id']));
    final url = _lesson['resource_url'], file = _lesson['object_path'];
    return Scaffold(
      appBar: AppBar(
        title: Text.user(_t(_lesson['title'])),
        actions: [
          if (widget.edit != null) ...[
            IconButton(
              tooltip: tr('Leçon audio'),
              onPressed: _busy || _recording ? null : _addSound,
              icon: const Icon(Icons.mic_rounded),
            ),
            IconButton(
              tooltip: tr('Joindre un fichier'),
              onPressed: () => _try(() async {
                if (await widget.campus.attach(
                  'school_lessons',
                  _t(_lesson['id']),
                )) {
                  if (context.mounted) Navigator.pop(context);
                }
              }),
              icon: const Icon(Icons.attach_file_rounded),
            ),
            IconButton(
              tooltip: tr('Modifier'),
              onPressed: () async {
                final changed = await widget.edit!(_lesson);
                if (changed != null && mounted) {
                  setState(() => _lessons[_index] = changed);
                }
              },
              icon: const Icon(Icons.edit_rounded),
            ),
          ],
        ],
      ),
      body: SpaceBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_recording)
              VoiceRecorderBar(
                path: _soundPath,
                most: const Duration(minutes: 20),
                onDone: (m) {
                  setState(() => _recording = false);
                  _sound(
                    'lecon.${m.extension}',
                    m.bytes,
                    m.contentType,
                    m.durationMs,
                  );
                },
                onCancel: (problem) {
                  setState(() => _recording = false);
                  if (problem != null) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(problem)));
                  }
                },
              ),
            if (lessonSound(_lesson, 'audio_path') case final sound?)
              LessonAudio(sound),
            if (url != null)
              GlowRow(
                icon: Icons.play_circle_rounded,
                color: Nuit.rouge,
                title: 'Ouvrir la vidéo ou la page',
                onTap: () => _try(
                  () => launchUrl(
                    Uri.parse(_t(url)),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
            if (file != null)
              GlowRow(
                icon: Icons.download_rounded,
                color: Nuit.bleu,
                title: 'Télécharger le fichier',
                onTap: () => _try(() => widget.campus.download(_t(file))),
              ),
            const SizedBox(height: 10),
            SelectionArea(
              child: Text.user(
                _t(_lesson['body']),
                style: const TextStyle(fontSize: 17, height: 1.55),
              ),
            ),
            const SizedBox(height: 28),
            if (widget.student)
              done
                  ? OutlinedButton.icon(
                      onPressed: _busy ? null : _toggle,
                      icon: const Icon(Icons.check_circle_rounded),
                      label: const Text('Leçon terminée'),
                    )
                  : EnvolButton(
                      label: 'J’ai terminé cette leçon',
                      onPressed: _toggle,
                      busy: _busy,
                    ),
            if (_index + 1 < _lessons.length)
              GlowRow(
                icon: Icons.arrow_forward_rounded,
                color: Nuit.violet,
                title: 'Leçon suivante',
                subtitle: _t(_lessons[_index + 1]['title']),
                onTap: () => setState(() => _index++),
              ),
          ],
        ),
      ),
    );
  }
}

/// Le canal du cours : il existe dès que le cours est publié.
class CourseChannel extends StatefulWidget {
  const CourseChannel({
    super.key,
    required this.campus,
    required this.course,
    required this.people,
  });
  final Campus campus;
  final String course;
  final List<Line> people;

  @override
  State<CourseChannel> createState() => _CourseChannelState();
}

class _CourseChannelState extends State<CourseChannel> {
  final _input = TextEditingController();
  late final Stream<List<Line>> _messages;
  late List<Line> _people = widget.people;
  Timer? _reads;
  String? _last;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    NoticeService.entered('course:${widget.course}');
    _messages = widget.campus.messages(widget.course);
    _reads = Timer.periodic(const Duration(seconds: 15), (_) => _seen());
  }

  @override
  void dispose() {
    NoticeService.left('course:${widget.course}');
    _reads?.cancel();
    _input.dispose();
    super.dispose();
  }

  /// Le serveur note l'heure de lecture ; l'appareil ne l'écrit jamais.
  Future<void> _seen() async {
    try {
      final people = await widget.campus.people(widget.course);
      if (mounted) setState(() => _people = people);
    } catch (_) {
      // Les noms déjà affichés restent.
    }
  }

  Future<void> _read(String id) async {
    if (_last == id) return;
    _last = id;
    try {
      await widget.campus.read(widget.course);
    } catch (_) {
      _last = null;
      return;
    }
    await _seen();
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.campus.send(widget.course, body);
      _input.clear();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(error))));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final names = {for (final p in _people) p['id']: _t(p['name'])};
    return Column(
      children: [
        Expanded(
          child: StreamBuilder<List<Line>>(
            stream: _messages,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('Discussion indisponible.'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = snapshot.data!;
              if (rows.isEmpty) {
                return const Center(
                  child: SchoolEmpty(
                    Icons.forum_rounded,
                    'Le canal du cours est ouvert',
                    'Pose ta question : le professeur et la classe la verront.',
                  ),
                );
              }
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => unawaited(_read(_t(rows.first['id']))),
              );
              return ListView.builder(
                reverse: true,
                padding: EdgeInsets.symmetric(
                  horizontal: sideRoom(context, most: 828, least: 8),
                  vertical: 8,
                ),
                itemCount: rows.length,
                itemBuilder: (context, index) => _bubble(rows[index], names),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: sideRoom(context, most: 828, least: 8),
              vertical: 8,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    maxLength: 5000,
                    minLines: 1,
                    maxLines: 5,
                    decoration: InputDecoration(
                      hintText: tr('Message au cours'),
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                RoundAction(
                  icon: Icons.send_rounded,
                  color: Nuit.bleu,
                  tooltip: 'Envoyer',
                  busy: _sending,
                  onPressed: _send,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _bubble(Line row, Map<dynamic, String> names) {
    final mine = row['sender_id'] == widget.campus.me;
    final at = DateTime.tryParse(_t(row['created_at']));
    final seen = _people.where((p) {
      final when = DateTime.tryParse(_t(p['seen']));
      return p['id'] != widget.campus.me &&
          when != null &&
          at != null &&
          !when.isBefore(at);
    }).length;
    final local = at?.toLocal();
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          gradient: mine ? Nuit.bulle : null,
          color: mine ? null : Nuit.raised,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine)
              Text.user(
                names[row['sender_id']] ?? '',
                style: const TextStyle(
                  color: Nuit.aqua,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            Text.user(
              _t(row['body']),
              style: TextStyle(color: mine ? Colors.white : Nuit.text),
            ),
            const SizedBox(height: 3),
            Text.user(
              [
                if (local != null)
                  '${'${local.hour}'.padLeft(2, '0')}:${'${local.minute}'.padLeft(2, '0')}',
                if (mine && seen > 0) '${tr('Vu par')} $seen',
              ].join(' · '),
              style: TextStyle(
                fontSize: 12,
                color: mine ? Colors.white : Nuit.soft,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Les livres et documents que la personne a le droit d'ouvrir.
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.campus, required this.role});
  final Campus campus;
  final String role;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> with SchoolReads {
  static const _kinds = {
    'book': 'Livre',
    'article': 'Article',
    'thesis': 'Mémoire ou thèse',
    'video': 'Vidéo',
    'other': 'Autre document',
  };
  List<Line> _books = [], _classes = [], _faculties = [], _opens = [];
  String _search = '';

  bool get _staff =>
      const {'admin', 'teacher', 'prefect'}.contains(widget.role);

  @override
  Future<void> read() async {
    final all = await Future.wait([
      widget.campus.rows('school_library'),
      widget.campus.rows('school_classes'),
      widget.campus.rows('school_faculties'),
      widget.campus.rows('school_library_opens'),
    ]);
    _books = all[0];
    _classes = all[1];
    _faculties = all[2];
    _opens = all[3];
    _books.sort((a, b) => _t(a['title']).compareTo(_t(b['title'])));
  }

  Future<void> _add() async {
    final data = await schoolForm(context, 'Ajouter à la bibliothèque', [
      const SchoolField('title', 'Titre'),
      const SchoolField('author', 'Auteur', optional: true),
      const SchoolField('kind', 'Type', options: _kinds, initial: 'book'),
      const SchoolField(
        'resource_url',
        'Lien (https://), ou joignez un fichier ensuite',
        optional: true,
      ),
      SchoolField(
        'who',
        'Qui peut l’ouvrir',
        options: {
          if (widget.role == 'admin') 'school': 'Toute l’école',
          if (widget.role == 'admin')
            for (final f in _faculties) 'f:${f['id']}': _t(f['name']),
          for (final c in _classes) 'c:${c['id']}': _t(c['name']),
        },
      ),
      const SchoolField(
        'published',
        'Publication',
        options: {'false': 'Brouillon', 'true': 'Publié'},
        initial: 'true',
      ),
    ]);
    if (data == null) return;
    final who = data['who']!;
    await act(
      () => widget.campus.add('school_library', {
        'title': data['title'],
        'author': data['author'],
        'kind': data['kind'],
        'resource_url': data['resource_url']!.isEmpty
            ? null
            : data['resource_url'],
        'audience': who.startsWith('f:')
            ? 'faculty'
            : who.startsWith('c:')
            ? 'class'
            : 'school',
        'faculty_id': who.startsWith('f:') ? who.substring(2) : null,
        'class_id': who.startsWith('c:') ? who.substring(2) : null,
        'published': data['published'] == 'true',
      }),
    );
  }

  Future<void> _open(Line book) => act(() async {
    final url = book['resource_url'], file = book['object_path'];
    if (url == null && file == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ce document n’a pas encore de fichier.')),
      );
      return;
    }
    await widget.campus.opened(_t(book['id']));
    if (file != null) return widget.campus.download(_t(file));
    await launchUrl(Uri.parse(_t(url)), mode: LaunchMode.externalApplication);
  });

  @override
  Widget build(BuildContext context) {
    final wanted = _search.toLowerCase();
    final shown = _books
        .where(
          (b) => '${b['title']} ${b['author']}'.toLowerCase().contains(wanted),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Bibliothèque'),
        actions: [
          if (_staff && !loading && !failed)
            IconButton(
              tooltip: tr('Ajouter à la bibliothèque'),
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
      body: SpaceBody(
        child: state(
          () => Column(
            children: [
              if (_books.length > 5)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: tr('Titre ou auteur'),
                      prefixIcon: const Icon(Icons.search_rounded),
                    ),
                    onChanged: (v) => setState(() => _search = v),
                  ),
                ),
              if (shown.isEmpty)
                SchoolEmpty(
                  Icons.local_library_rounded,
                  _books.isEmpty
                      ? 'La bibliothèque est vide'
                      : 'Aucun document trouvé',
                  _staff
                      ? 'Touchez + pour ajouter un livre, un article ou une vidéo.'
                      : 'Les documents ouverts à ta classe arrivent ici.',
                ),
              for (final book in shown)
                GlowCard(
                  onTap: () => _open(book),
                  child: ListTile(
                    leading: GlowIcon(
                      switch (book['kind']) {
                        'video' => Icons.play_circle_rounded,
                        'article' => Icons.article_rounded,
                        'thesis' => Icons.school_rounded,
                        'other' => Icons.description_rounded,
                        _ => Icons.menu_book_rounded,
                      },
                      color: Nuit.bleu,
                      size: 42,
                    ),
                    title: Text.user(_t(book['title'])),
                    subtitle: Text.user(
                      [
                        _t(book['author']),
                        tr(_kinds[book['kind']] ?? ''),
                        if (book['published'] != true) tr('Brouillon'),
                        if (_staff)
                          '${_opens.where((o) => o['document_id'] == book['id']).length} ${tr('lecteurs')}',
                      ].where((x) => x.isNotEmpty).join(' · '),
                    ),
                    trailing: !_staff
                        ? null
                        : PopupMenuButton<String>(
                            onSelected: (choice) async {
                              final id = _t(book['id']);
                              if (choice == 'file') {
                                await act(
                                  () => widget.campus.attach(
                                    'school_library',
                                    id,
                                  ),
                                );
                              } else if (choice == 'show') {
                                await act(
                                  () => widget.campus.change(
                                    'school_library',
                                    id,
                                    {'published': book['published'] != true},
                                  ),
                                );
                              } else if (await sure(
                                'Supprimer ce document ?',
                                'Il disparaît de la bibliothèque pour tout le monde.',
                              )) {
                                await act(
                                  () => widget.campus.remove(
                                    'school_library',
                                    id,
                                  ),
                                );
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'file',
                                child: Text('Joindre un fichier'),
                              ),
                              PopupMenuItem(
                                value: 'show',
                                child: Text(
                                  book['published'] == true
                                      ? 'Retirer'
                                      : 'Publier',
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Supprimer'),
                              ),
                            ],
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Les facultés, et la faculté de chaque classe.
class FacultiesPage extends StatefulWidget {
  const FacultiesPage({super.key, required this.campus});
  final Campus campus;

  @override
  State<FacultiesPage> createState() => _FacultiesPageState();
}

class _FacultiesPageState extends State<FacultiesPage> with SchoolReads {
  List<Line> _faculties = [], _classes = [];

  @override
  Future<void> read() async {
    _faculties = await widget.campus.rows('school_faculties');
    _classes = await widget.campus.rows('school_classes');
  }

  Future<void> _add() async {
    final data = await schoolForm(context, 'Ajouter une faculté', const [
      SchoolField('name', 'Nom de la faculté'),
    ]);
    if (data != null) {
      await act(() => widget.campus.add('school_faculties', data));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const GlowTitle('Facultés'),
      actions: [
        IconButton(
          tooltip: tr('Ajouter une faculté'),
          onPressed: _add,
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    ),
    body: SpaceBody(
      child: state(
        () => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_faculties.isEmpty)
              const SchoolEmpty(
                Icons.account_balance_rounded,
                'Aucune faculté',
                'Touchez + pour ajouter Sciences, Droit, Médecine…',
              ),
            for (final faculty in _faculties)
              GlowCard(
                child: ListTile(
                  leading: GlowIcon(
                    Icons.account_balance_rounded,
                    color: Nuit.of(_t(faculty['name'])),
                    size: 42,
                  ),
                  title: Text.user(_t(faculty['name'])),
                  subtitle: Text.user(
                    '${_classes.where((c) => c['faculty_id'] == faculty['id']).length} ${tr('classes')}',
                  ),
                  trailing: IconButton(
                    tooltip: tr('Supprimer'),
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () async {
                      if (await sure(
                        'Supprimer cette faculté ?',
                        'Ses classes et leurs cours restent, sans faculté.',
                      )) {
                        await act(
                          () => widget.campus.remove(
                            'school_faculties',
                            _t(faculty['id']),
                          ),
                        );
                      }
                    },
                  ),
                ),
              ),
            if (_faculties.isNotEmpty && _classes.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'La faculté de chaque classe',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              for (final c in _classes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('${c['id']}${c['faculty_id']}'),
                    initialValue: _t(c['faculty_id']),
                    isExpanded: true,
                    decoration: InputDecoration(labelText: _t(c['name'])),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Aucune')),
                      for (final f in _faculties)
                        DropdownMenuItem(
                          value: _t(f['id']),
                          child: Text.user(_t(f['name'])),
                        ),
                    ],
                    onChanged: (value) => act(
                      () => widget.campus.change(
                        'school_classes',
                        _t(c['id']),
                        {'faculty_id': value!.isEmpty ? null : value},
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Ce que chaque personne peut faire, en plus ou en moins de son rôle.
class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key, required this.campus});
  final Campus campus;

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> with SchoolReads {
  static const _labels = {
    'content.publish': 'Publier leçons, devoirs et annonces',
    'courses.manage': 'Gérer les cours et les modules',
    'grades.write': 'Corriger et noter',
    'attendance.write': 'Faire l’appel',
    'library.manage': 'Gérer la bibliothèque',
    'library.read': 'Lire la bibliothèque',
    'channel.post': 'Écrire dans le canal d’un cours',
    'live.host': 'Donner un cours en direct',
    'pupils.manage': 'Inscrire et suivre les élèves',
    'fees.manage': 'Gérer les frais et la caisse',
    'discipline.write': 'Noter la discipline',
    'results.view': 'Voir les résultats des classes',
  };
  List<Line> _members = [], _set = [], _classes = [], _faculties = [];
  Line? _who;
  String _where = '';

  @override
  Future<void> read() async {
    final all = await Future.wait([
      widget.campus.members(),
      widget.campus.rows('school_member_permissions'),
      widget.campus.rows('school_classes'),
      widget.campus.rows('school_faculties'),
    ]);
    _members = all[0];
    _set = all[1];
    _classes = all[2];
    _faculties = all[3];
    _members.removeWhere(
      (m) =>
          const {'admin', 'parent', 'former'}.contains(m['role']) ||
          m['account'] == false,
    );
  }

  String? get _class => _where.startsWith('c:') ? _where.substring(2) : null;
  String? get _faculty => _where.startsWith('f:') ? _where.substring(2) : null;

  String _effect(String permission) {
    final row = _set
        .where(
          (s) =>
              s['user_id'] == _who!['user_id'] &&
              s['permission'] == permission &&
              s['class_id'] == _class &&
              s['faculty_id'] == _faculty,
        )
        .firstOrNull;
    return row == null
        ? 'default'
        : row['allowed'] == true
        ? 'allow'
        : 'deny';
  }

  Widget _person(Line member) => GlowRow(
    icon: member['role'] != 'student'
        ? Icons.co_present_rounded
        : Icons.school_rounded,
    color: member['role'] != 'student' ? Nuit.violet : Nuit.bleu,
    title: _t(member['name']),
    subtitle: memberRoles[member['role']] ?? '',
    trailing: switch (_set
        .where((s) => s['user_id'] == member['user_id'])
        .length) {
      0 => null,
      final n => Badge(label: Text.user('$n'), backgroundColor: Nuit.orange),
    },
    onTap: () => setState(() => _who = member),
  );

  Widget _rules() {
    final teacher = _who!['role'] != 'student';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '« Rôle » garde ce que son rôle permet déjà. Un refus passe toujours avant un accord.',
          style: TextStyle(color: Nuit.soft),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _where,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Où')),
          items: [
            const DropdownMenuItem(value: '', child: Text('Toute l’école')),
            for (final f in _faculties)
              DropdownMenuItem(
                value: 'f:${f['id']}',
                child: Text.user(_t(f['name'])),
              ),
            for (final c in _classes)
              DropdownMenuItem(
                value: 'c:${c['id']}',
                child: Text.user(_t(c['name'])),
              ),
          ],
          onChanged: (value) => setState(() => _where = value ?? ''),
        ),
        const SizedBox(height: 14),
        for (final entry in _labels.entries)
          if (teacher ||
              entry.key == 'library.read' ||
              entry.key == 'channel.post')
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.value,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(
                        value: 'default',
                        label: Text('Rôle'),
                      ),
                      if (teacher)
                        const ButtonSegment(
                          value: 'allow',
                          label: Text('Autorisé'),
                        ),
                      const ButtonSegment(value: 'deny', label: Text('Refusé')),
                    ],
                    selected: {_effect(entry.key)},
                    onSelectionChanged: (choice) => act(
                      () => widget.campus.permit(
                        _t(_who!['user_id']),
                        entry.key,
                        choice.first,
                        classId: _class,
                        faculty: _faculty,
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _who == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) setState(() => _who = null);
    },
    child: Scaffold(
      appBar: AppBar(
        title: _who == null
            ? const GlowTitle('Permissions')
            : Text.user(_t(_who!['name'])),
      ),
      body: SpaceBody(
        child: state(
          () => _who != null
              ? _rules()
              : _members.isEmpty
              ? const SchoolEmpty(
                  Icons.group_rounded,
                  'Aucun membre à régler',
                  'Les enseignants et les élèves acceptés arrivent ici.',
                )
              : Column(children: [for (final m in _members) _person(m)]),
        ),
      ),
    ),
  );
}

/// Le journal des actions sensibles : on y ajoute, on n'y efface jamais.
class JournalPage extends StatefulWidget {
  const JournalPage({super.key, required this.campus});
  final Campus campus;

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> with SchoolReads {
  static const _things = {
    'faculties': 'Faculté',
    'courses': 'Cours',
    'library': 'Bibliothèque',
    'member_permissions': 'Permission',
    'teacher_assignments': 'Professeur affecté',
    'enrollments': 'Inscription',
    'memberships': 'Membre',
    'lessons': 'Leçon',
    'items': 'Contenu',
    'submission': 'Copie',
    'report': 'Bulletin',
    'parent': 'Parent',
    'absence': 'Absence',
    'fee': 'Frais',
    'payment': 'Paiement',
    'school': 'École',
    'subscription': 'Abonnement',
    'membership': 'Adhésion',
    'live': 'Direct',
    'assessment': 'Épreuve',
    'marks': 'Notes',
    'roll': 'Appel',
    'term': 'Période',
    'head': 'Titulaire',
    'program': 'Maxima',
    'member': 'Membre',
    'pupil': 'Élève',
  };
  static const _acts = {
    'insert': 'ajout',
    'update': 'changement',
    'delete': 'suppression',
    'graded': 'note',
    'started': 'début',
    'signed': 'signature',
    'justified': 'justification',
    'removed': 'retrait',
    'created': 'création',
    'paid': 'paiement',
    'cancelled': 'annulation',
    'payment_cancelled': 'paiement annulé',
    'confirmed': 'confirmation',
    'changed': 'changement',
    'published': 'publication',
    'saved': 'enregistrement',
    'taken': 'appel fait',
    'corrected': 'correction',
    'closed': 'clôture',
    'reopened': 'réouverture',
    'left': 'départ',
    'role': 'nouveau rôle',
    'account': 'compte relié',
    'code': 'code utilisé',
    'brand': 'image',
    'accepted': 'acceptation',
    'refused': 'refus',
    'deleted': 'suppression',
  };
  Line _data = const {'intact': true, 'rows': []};

  @override
  Future<void> read() async => _data = await widget.campus.journal();

  String _say(String action) {
    final [thing, ...rest] = action.split('.');
    final act = rest.join('.');
    return '${tr(_things[thing] ?? thing)} : ${tr(_acts[act] ?? act)}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Journal')),
    body: SpaceBody(
      child: state(() {
        final intact = _data['intact'] == true;
        return Column(
          children: [
            GlowRow(
              icon: intact ? Icons.verified_rounded : Icons.gpp_bad_rounded,
              color: intact ? Nuit.vert : Nuit.rouge,
              title: intact ? 'Journal intact' : 'Journal modifié',
              subtitle: intact
                  ? 'Personne ne peut changer ni effacer une ligne.'
                  : 'Une ligne ne correspond plus à son empreinte.',
            ),
            const SizedBox(height: 8),
            for (final row in _data['rows'] as List)
              ListTile(
                dense: true,
                title: Text.user(_say(_t(row['action']))),
                subtitle: Text.user(
                  [
                    _t(row['who']),
                    if (DateTime.tryParse(_t(row['at']))?.toLocal()
                        case final at?)
                      '${shownDay(at)}, ${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')}',
                  ].where((x) => x.isNotEmpty).join(' · '),
                ),
              ),
          ],
        );
      }),
    ),
  );
}

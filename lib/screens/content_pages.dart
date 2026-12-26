import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../config/supabase_config.dart';
import '../services/notice_service.dart';
import '../services/product_content_service.dart';
import '../utils/ui_helpers.dart';

class LearningResourcesPage extends StatefulWidget {
  const LearningResourcesPage({super.key});

  @override
  State<LearningResourcesPage> createState() => _LearningResourcesPageState();
}

class _LearningResourcesPageState extends State<LearningResourcesPage> {
  late Future<List<LearningResource>> _resources;
  late Future<List<LearningExercise>> _exercises;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _resources = ProductContentService.listLearningResources();
    _exercises = ProductContentService.listLearningExercises();
  }

  Future<void> _openResource(
    BuildContext context,
    LearningResource resource,
  ) async {
    try {
      await ProductContentService.cacheOffline(
        id: 'course_${resource.id}',
        title: resource.title,
        fileName: resource.fileName,
        contentType: resource.contentType,
        objectPath: resource.objectPath,
      );
      final local = (await ProductContentService.listOfflineContent())
          .firstWhere((item) => item.id == 'course_${resource.id}');
      if (!context.mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => OfflineContentViewer(item: local)),
      );
    } catch (_) {
      if (context.mounted) {
        showMsg(context, 'Impossible de télécharger ce cours.', isError: true);
      }
    }
  }

  Future<void> _answerExercise(LearningExercise exercise) async {
    final controller = TextEditingController(text: exercise.myAnswer ?? '');
    final answer = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(exercise.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(exercise.instructions),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              maxLines: 7,
              maxLength: 10000,
              decoration: const InputDecoration(
                labelText: 'Votre réponse',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(
              exercise.myAnswer == null ? 'Envoyer' : 'Mettre à jour',
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    if (answer == null) return;
    try {
      await ProductContentService.submitExerciseAnswer(exercise.id, answer);
      if (!mounted) return;
      setState(_reload);
      showMsg(context, 'Réponse enregistrée.');
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Impossible d’enregistrer la réponse.', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cours & PDF'),
        actions: [
          IconButton(
            tooltip: 'Contenus hors connexion',
            icon: const Icon(Icons.offline_pin_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const OfflineContentPage()),
            ),
          ),
        ],
      ),
      body: FutureBuilder<List<LearningResource>>(
        future: _resources,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const _LoadError(
              message: 'Impossible de charger la bibliothèque.',
            );
          }
          final resources = snapshot.data ?? const <LearningResource>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Bibliothèque',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              if (resources.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: Text(
                    'Les cours publiés par l’équipe apparaîtront ici.',
                    style: TextStyle(color: Colors.white70),
                  ),
                )
              else
                ...resources.map(
                  (resource) => Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF26307A),
                        child: Icon(
                          Icons.picture_as_pdf_outlined,
                          color: Color(0xFF5CE1F2),
                        ),
                      ),
                      title: Text(resource.title),
                      subtitle: Text(
                        resource.description.isEmpty
                            ? resource.fileName
                            : resource.description,
                      ),
                      trailing: const Icon(Icons.download_outlined),
                      onTap: () => _openResource(context, resource),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Text('Exercices', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              FutureBuilder<List<LearningExercise>>(
                future: _exercises,
                builder: (context, exerciseSnapshot) {
                  if (exerciseSnapshot.connectionState !=
                      ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (exerciseSnapshot.hasError) {
                    return const Text('Impossible de charger les exercices.');
                  }
                  final exercises =
                      exerciseSnapshot.data ?? const <LearningExercise>[];
                  if (exercises.isEmpty) {
                    return const Text(
                      'Aucun exercice publié pour le moment.',
                      style: TextStyle(color: Colors.white70),
                    );
                  }
                  return Column(
                    children: exercises.map((exercise) {
                      final due = exercise.dueAt;
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.assignment_outlined),
                          title: Text(exercise.title),
                          subtitle: Text(
                            [
                              if (exercise.resourceTitle != null)
                                exercise.resourceTitle!,
                              if (due != null)
                                'À rendre le ${DateFormat('dd/MM/yyyy HH:mm').format(due)}',
                              exercise.instructions,
                              if (exercise.mySubmittedAt != null)
                                'Réponse envoyée le ${DateFormat('dd/MM/yyyy HH:mm').format(exercise.mySubmittedAt!)}',
                            ].join('\n'),
                          ),
                          isThreeLine: true,
                          trailing: Icon(
                            exercise.myAnswer == null
                                ? Icons.edit_note_outlined
                                : Icons.check_circle_outline,
                          ),
                          onTap: () => _answerExercise(exercise),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class SchoolAgendaPage extends StatefulWidget {
  const SchoolAgendaPage({super.key});

  @override
  State<SchoolAgendaPage> createState() => _SchoolAgendaPageState();
}

class _SchoolAgendaPageState extends State<SchoolAgendaPage> {
  late Future<List<SchoolEvent>> _events;

  @override
  void initState() {
    super.initState();
    _events = ProductContentService.listSchoolEvents(from: DateTime.now());
  }

  Future<void> _reload() async {
    final next = ProductContentService.listSchoolEvents(from: DateTime.now());
    setState(() => _events = next);
    try {
      await next;
    } catch (_) {
      // The FutureBuilder presents the error state.
    }
  }

  Future<void> _editEvent([SchoolEvent? event]) async {
    final draft = await showDialog<_AgendaEventDraft>(
      context: context,
      builder: (_) => _AgendaEventEditor(event: event),
    );
    if (draft == null) return;
    try {
      await ProductContentService.saveSchoolEvent(
        id: event?.id,
        title: draft.title,
        description: draft.description,
        startsAt: draft.startsAt,
        endsAt: draft.endsAt,
      );
      if (!mounted) return;
      showMsg(
        context,
        event == null ? 'Événement ajouté.' : 'Événement modifié.',
      );
      NoticeService.soon();
      await _reload();
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Impossible d’enregistrer cet événement.',
          isError: true,
        );
      }
    }
  }

  Future<void> _deleteEvent(SchoolEvent event) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer l’événement ?'),
        content: Text('« ${event.title} » sera retiré de votre agenda.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ProductContentService.deleteSchoolEvent(event.id);
      if (mounted) showMsg(context, 'Événement supprimé.');
      await _reload();
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Impossible de supprimer cet événement.',
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final myId = supabase.auth.currentUser?.id;
    return Scaffold(
      appBar: AppBar(title: const Text('Agenda scolaire')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editEvent(),
        backgroundColor: const Color(0xFF8B5CF6),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Événement'),
      ),
      body: FutureBuilder<List<SchoolEvent>>(
        future: _events,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const _LoadError(message: 'Impossible de charger l’agenda.');
          }
          final events = snapshot.data ?? const <SchoolEvent>[];
          if (events.isEmpty) {
            return const _EmptyState(
              icon: Icons.calendar_month_outlined,
              title: 'Aucun événement à venir',
              detail: 'Ajoutez vos cours, devoirs et activités avec le bouton Événement.',
            );
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: events.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final event = events[index];
                final start = event.startsAt;
                final sameDay =
                    event.startsAt.year == event.endsAt.year &&
                    event.startsAt.month == event.endsAt.month &&
                    event.startsAt.day == event.endsAt.day;
                final timeLabel = sameDay
                    ? '${DateFormat('dd/MM/yyyy · HH:mm').format(start)} – ${DateFormat('HH:mm').format(event.endsAt)}'
                    : '${DateFormat('dd/MM/yyyy · HH:mm').format(start)} – ${DateFormat('dd/MM/yyyy · HH:mm').format(event.endsAt)}';
                final canEdit = !event.isShared && event.userId == myId;
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFF26307A),
                      child: Icon(
                        Icons.event_outlined,
                        color: Color(0xFF5CE1F2),
                      ),
                    ),
                    title: Text(event.title),
                    subtitle: Text(
                      event.description.isEmpty
                          ? timeLabel
                          : '$timeLabel\n${event.description}',
                    ),
                    isThreeLine: event.description.isNotEmpty,
                    trailing: canEdit
                        ? PopupMenuButton<String>(
                            onSelected: (value) => value == 'edit'
                                ? _editEvent(event)
                                : _deleteEvent(event),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('Modifier'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Supprimer'),
                              ),
                            ],
                          )
                        : null,
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _AgendaEventDraft {
  final String title;
  final String description;
  final DateTime startsAt;
  final DateTime endsAt;

  const _AgendaEventDraft({
    required this.title,
    required this.description,
    required this.startsAt,
    required this.endsAt,
  });
}

class _AgendaEventEditor extends StatefulWidget {
  final SchoolEvent? event;
  const _AgendaEventEditor({this.event});

  @override
  State<_AgendaEventEditor> createState() => _AgendaEventEditorState();
}

class _AgendaEventEditorState extends State<_AgendaEventEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _description;
  late DateTime _startsAt;
  late DateTime _endsAt;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _startsAt =
        widget.event?.startsAt ??
        DateTime(now.year, now.month, now.day, now.hour + 1);
    _endsAt = widget.event?.endsAt ?? _startsAt.add(const Duration(hours: 1));
    _title = TextEditingController(text: widget.event?.title ?? '');
    _description = TextEditingController(text: widget.event?.description ?? '');
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool starts) async {
    final current = starts ? _startsAt : _endsAt;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (date == null) return;
    setState(() {
      final changed = DateTime(
        date.year,
        date.month,
        date.day,
        current.hour,
        current.minute,
      );
      if (starts) {
        _startsAt = changed;
        if (!_endsAt.isAfter(_startsAt)) {
          _endsAt = _startsAt.add(const Duration(hours: 1));
        }
      } else {
        _endsAt = changed;
      }
    });
  }

  Future<void> _pickTime(bool starts) async {
    final current = starts ? _startsAt : _endsAt;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null) return;
    setState(() {
      final changed = DateTime(
        current.year,
        current.month,
        current.day,
        time.hour,
        time.minute,
      );
      if (starts) {
        _startsAt = changed;
        if (!_endsAt.isAfter(_startsAt)) {
          _endsAt = _startsAt.add(const Duration(hours: 1));
        }
      } else {
        _endsAt = changed;
      }
    });
  }

  Widget _dateTimeRow(String label, DateTime value, bool starts) => Row(
    children: [
      Expanded(child: Text(label)),
      TextButton(
        onPressed: () => _pickDate(starts),
        child: Text(DateFormat('dd/MM/yyyy').format(value)),
      ),
      TextButton(
        onPressed: () => _pickTime(starts),
        child: Text(DateFormat('HH:mm').format(value)),
      ),
    ],
  );

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (!_endsAt.isAfter(_startsAt)) {
      showMsg(
        context,
        'L’heure de fin doit être après l’heure de début.',
        isError: true,
      );
      return;
    }
    Navigator.pop(
      context,
      _AgendaEventDraft(
        title: _title.text.trim(),
        description: _description.text.trim(),
        startsAt: _startsAt,
        endsAt: _endsAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.event == null ? 'Nouvel événement' : 'Modifier l’événement',
    ),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _title,
              autofocus: true,
              maxLength: 180,
              decoration: const InputDecoration(labelText: 'Titre'),
              validator: (value) =>
                  value?.trim().isNotEmpty == true ? null : 'Entrez un titre.',
            ),
            TextField(
              controller: _description,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            const SizedBox(height: 8),
            _dateTimeRow('Début', _startsAt, true),
            _dateTimeRow('Fin', _endsAt, false),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Enregistrer')),
    ],
  );
}

class LearningAdminPage extends StatefulWidget {
  const LearningAdminPage({super.key});

  @override
  State<LearningAdminPage> createState() => _LearningAdminPageState();
}

class _LearningAdminPageState extends State<LearningAdminPage> {
  bool _loadingRole = true;
  bool _saving = false;
  String? _role;
  late Future<List<LearningResource>> _resources;
  late Future<List<LearningExercise>> _exercises;
  late Future<List<SchoolEvent>> _events;

  @override
  void initState() {
    super.initState();
    _reload();
    _loadRole();
  }

  void _reload() {
    _resources = ProductContentService.listAllLearningResources();
    _exercises = ProductContentService.listAllLearningExercises();
    _events = ProductContentService.listSchoolEvents();
  }

  Future<void> _loadRole() async {
    try {
      final userId = supabase.auth.currentUser?.id;
      final row = userId == null
          ? null
          : await supabase
                .from('profiles')
                .select('app_role')
                .eq('id', userId)
                .single();
      if (mounted) {
        setState(() {
          _role = row?['app_role']?.toString();
          _loadingRole = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingRole = false);
    }
  }

  bool get _canManage => _role == 'admin' || _role == 'teacher';

  Future<void> _addPdf() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null || !mounted) return;
    final length = await file.length();
    if (!mounted) return;
    if (length == null || length < 1 || length > maxConversationFileBytes) {
      showMsg(context, 'Le PDF doit faire au plus 25 Mo.', isError: true);
      return;
    }
    final title = TextEditingController(
      text: file.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
    );
    final description = TextEditingController();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Publier un cours PDF'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            TextField(
              controller: title,
              maxLength: 180,
              decoration: const InputDecoration(labelText: 'Titre'),
            ),
            TextField(
              controller: description,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, [
              title.text.trim(),
              description.text.trim(),
            ]),
            child: const Text('Publier'),
          ),
        ],
      ),
    );
    title.dispose();
    description.dispose();
    if (values == null || values.first.trim().isEmpty) return;
    setState(() => _saving = true);
    try {
      await ProductContentService.publishLearningResource(
        title: values[0],
        description: values[1],
        fileName: file.name,
        bytes: await file.readAsBytes(),
      );
      if (mounted) {
        setState(_reload);
        showMsg(context, 'Cours publié.');
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Publication impossible. Vérifiez le rôle et la taille du PDF.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addExercise() async {
    final resources = await ProductContentService.listAllLearningResources();
    if (!mounted) return;
    final title = TextEditingController();
    final instructions = TextEditingController();
    String? resourceId;
    final values = await showDialog<List<String?>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Créer un exercice'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  maxLength: 180,
                  decoration: const InputDecoration(labelText: 'Titre'),
                ),
                TextField(
                  controller: instructions,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Consigne'),
                ),
                if (resources.isNotEmpty)
                  DropdownButtonFormField<String?>(
                    initialValue: resourceId,
                    decoration: const InputDecoration(
                      labelText: 'Cours associé (facultatif)',
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Aucun cours'),
                      ),
                      ...resources.map(
                        (item) => DropdownMenuItem<String?>(
                          value: item.id,
                          child: Text(
                            item.title,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (value) => refresh(() => resourceId = value),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, [
                title.text.trim(),
                instructions.text.trim(),
                resourceId,
              ]),
              child: const Text('Publier'),
            ),
          ],
        ),
      ),
    );
    title.dispose();
    instructions.dispose();
    if (values == null || values[0]!.isEmpty || values[1]!.isEmpty) return;
    setState(() => _saving = true);
    try {
      await ProductContentService.publishLearningExercise(
        title: values[0]!,
        instructions: values[1]!,
        resourceId: values.length > 2 ? values[2] : null,
      );
      if (mounted) {
        setState(_reload);
        showMsg(context, 'Exercice publié.');
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Publication de l’exercice impossible.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    try {
      await action();
      if (mounted) {
        setState(_reload);
        showMsg(context, success);
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Action impossible. Vérifiez vos droits.',
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gestion pédagogique')),
    body: _loadingRole
        ? const Center(child: CircularProgressIndicator())
        : !_canManage
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Accès réservé aux enseignants et administrateurs. Un administrateur doit vous attribuer ce rôle dans Supabase.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        : Stack(
            children: [
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _saving ? null : _addPdf,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Publier un PDF'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _addExercise,
                        icon: const Icon(Icons.post_add),
                        label: const Text('Créer un exercice'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : () => _editSharedEvent(),
                        icon: const Icon(Icons.event),
                        label: const Text('Événement partagé'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Text('Cours', style: Theme.of(context).textTheme.titleLarge),
                  FutureBuilder<List<LearningResource>>(
                    future: _resources,
                    builder: (context, snapshot) => _adminList(
                      snapshot,
                      (item) => Card(
                        child: SwitchListTile(
                          value: item.published,
                          title: Text(item.title),
                          subtitle: Text(item.fileName),
                          onChanged: (value) => _run(
                            () =>
                                ProductContentService.setLearningResourcePublished(
                                  item.id,
                                  value,
                                ),
                            value ? 'Cours publié.' : 'Cours masqué.',
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Exercices',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  FutureBuilder<List<LearningExercise>>(
                    future: _exercises,
                    builder: (context, snapshot) => _adminList(
                      snapshot,
                      (item) => Card(
                        child: SwitchListTile(
                          value: item.published,
                          title: Text(item.title),
                          subtitle: Text(
                            item.instructions,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          secondary: IconButton(
                            tooltip: 'Voir les réponses',
                            icon: const Icon(Icons.visibility_outlined),
                            onPressed: () => _showExerciseSubmissions(item),
                          ),
                          onChanged: (value) => _run(
                            () =>
                                ProductContentService.setLearningExercisePublished(
                                  item.id,
                                  value,
                                ),
                            value ? 'Exercice publié.' : 'Exercice masqué.',
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Événements partagés',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  FutureBuilder<List<SchoolEvent>>(
                    future: _events,
                    builder: (context, snapshot) => _adminList(
                      snapshot,
                      (item) => !item.isShared
                          ? const SizedBox.shrink()
                          : Card(
                              child: ListTile(
                                title: Text(item.title),
                                subtitle: Text(
                                  DateFormat('dd/MM/yyyy HH:mm')
                                      .format(item.startsAt),
                                ),
                                onTap: () => _editSharedEvent(item),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => _run(
                                    () =>
                                        ProductContentService.deleteSchoolEvent(
                                          item.id,
                                        ),
                                    'Événement supprimé.',
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ],
              ),
              if (_saving)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Color(0x55000000),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
            ],
          ),
  );

  Widget _adminList<T>(
    AsyncSnapshot<List<T>> snapshot,
    Widget Function(T) tile,
  ) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: LinearProgressIndicator(),
      );
    }
    if (snapshot.hasError) {
      return const Text('Impossible de charger cette section.');
    }
    final items = snapshot.data ?? <T>[];
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Text('Aucun élément pour le moment.'),
      );
    }
    return Column(children: items.map(tile).toList());
  }

  Future<void> _editSharedEvent([SchoolEvent? event]) async {
    final draft = await showDialog<_AgendaEventDraft>(
      context: context,
      builder: (_) => _AgendaEventEditor(event: event),
    );
    if (draft == null) return;
    try {
      await ProductContentService.saveSharedSchoolEvent(
        id: event?.id,
        title: draft.title,
        description: draft.description,
        startsAt: draft.startsAt,
        endsAt: draft.endsAt,
      );
      if (mounted) {
        setState(_reload);
        showMsg(
          context,
          event == null ? 'Événement partagé publié.' : 'Événement modifié.',
        );
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Publication de l’événement impossible.',
          isError: true,
        );
      }
    }
  }

  Future<void> _showExerciseSubmissions(LearningExercise exercise) async {
    try {
      final submissions = await ProductContentService.listExerciseSubmissions(
        exercise.id,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.75,
            child: submissions.isEmpty
                ? const Center(child: Text('Aucune réponse reçue.'))
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        exercise.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      ...submissions.map(
                        (submission) => Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  submission.studentName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  DateFormat('dd/MM/yyyy HH:mm')
                                      .format(submission.submittedAt),
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SelectableText(submission.answer),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Impossible de charger les réponses.', isError: true);
      }
    }
  }
}

class ConversationFilesPage extends StatelessWidget {
  const ConversationFilesPage({super.key});

  Future<void> _cache(
    BuildContext context,
    ConversationAttachment attachment,
  ) async {
    try {
      await ProductContentService.cacheOffline(
        id: 'attachment_${attachment.id}',
        title: attachment.conversationTitle ?? 'Fichier de conversation',
        fileName: attachment.fileName,
        contentType: attachment.contentType,
        objectPath: attachment.objectPath,
      );
      if (context.mounted) {
        showMsg(
          context,
          'Fichier enregistré pour une consultation hors connexion.',
        );
      }
    } catch (_) {
      if (context.mounted) {
        showMsg(context, 'Téléchargement impossible.', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fichiers partagés'),
        actions: [
          IconButton(
            tooltip: 'Hors connexion',
            icon: const Icon(Icons.offline_pin_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const OfflineContentPage()),
            ),
          ),
        ],
      ),
      body: FutureBuilder<List<ConversationAttachment>>(
        future: ProductContentService.listAllAttachments(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const _LoadError(
              message: 'Impossible de charger les fichiers.',
            );
          }
          final files = snapshot.data ?? const <ConversationAttachment>[];
          if (files.isEmpty) {
            return const _EmptyState(
              icon: Icons.folder_open_outlined,
              title: 'Aucun fichier partagé',
              detail:
                  'Les pièces jointes de vos conversations apparaîtront ici.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: files.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final file = files[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.attach_file),
                  title: Text(file.fileName),
                  subtitle: Text(
                    '${file.conversationTitle ?? 'Conversation'} · ${_formatSize(file.sizeBytes)}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Enregistrer hors connexion',
                    icon: const Icon(Icons.download_for_offline_outlined),
                    onPressed: () => _cache(context, file),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class OfflineContentPage extends StatelessWidget {
  const OfflineContentPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contenus hors connexion')),
      body: FutureBuilder<List<OfflineContent>>(
        future: ProductContentService.listOfflineContent(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const _LoadError(
              message: 'Impossible de lire les contenus enregistrés.',
            );
          }
          final items = snapshot.data ?? const <OfflineContent>[];
          if (items.isEmpty) {
            return const _EmptyState(
              icon: Icons.cloud_download_outlined,
              title: 'Aucun contenu enregistré',
              detail: 'Téléchargez un cours ou un fichier pour le consulter sans Internet.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = items[index];
              return Card(
                child: ListTile(
                  leading: Icon(
                    item.contentType == 'application/pdf'
                        ? Icons.picture_as_pdf_outlined
                        : Icons.insert_drive_file_outlined,
                  ),
                  title: Text(item.title),
                  subtitle: Text(item.fileName),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => OfflineContentViewer(item: item),
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'Supprimer la copie locale',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await ProductContentService.removeOfflineContent(item);
                      if (context.mounted) {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const OfflineContentPage(),
                          ),
                        );
                      }
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class OfflineContentViewer extends StatelessWidget {
  final OfflineContent item;

  const OfflineContentViewer({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Scaffold(
        appBar: AppBar(title: Text(item.title)),
        body: FutureBuilder(
          future: ProductContentService.readWebOffline(item),
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return const Center(child: Text('Copie locale indisponible.'));
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            final bytes = snapshot.data!;
            if (item.contentType == 'application/pdf')
              return PdfViewer.data(bytes, sourceName: item.id);
            if (item.contentType.startsWith('image/'))
              return Center(
                child: InteractiveViewer(child: Image.memory(bytes)),
              );
            return const Center(
              child: Text('Aperçu indisponible pour ce format.'),
            );
          },
        ),
      );
    }
    final file = File(item.localPath);
    return Scaffold(
      appBar: AppBar(title: Text(item.title)),
      body: item.contentType == 'application/pdf'
          ? PdfViewer.file(item.localPath)
          : item.contentType.startsWith('image/')
          ? Center(child: InteractiveViewer(child: Image.file(file)))
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '${item.fileName} est enregistré sur cet appareil. Le lecteur intégré prend en charge les PDF et les images.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
    );
  }
}

class _LoadError extends StatelessWidget {
  final String message;
  const _LoadError({required this.message});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 52, color: Colors.black38),
          const SizedBox(height: 14),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      ),
    ),
  );
}

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes o';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} Ko';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
}

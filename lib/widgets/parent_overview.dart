import '../ui.dart';

import 'fee_list.dart';
import 'nuit.dart';

typedef ParentRow = Map<String, dynamic>;

const parentRelations = {
  'mother': 'Mère',
  'father': 'Père',
  'guardian': 'Tuteur ou tutrice',
};

const parentLinkStates = {
  'pending': 'En attente de l’école',
  'accepted': 'Validé par l’école',
  'refused': 'Refusé par l’école',
  'removed': 'Retiré',
};

/// Message compréhensible pour une erreur du rôle parent.
String parentError(Object error) {
  final text = error.toString();
  for (final entry in const {
    'student_cannot_be_parent':
        'Un compte élève ne peut pas être aussi un compte parent.',
    'parent_cannot_be_student':
        'Ce compte est déjà celui d’un parent dans cette école.',
    'child_request_exists': 'Une demande attend déjà pour cet enfant.',
    'too_many_child_requests':
        'Trop de demandes. Réessayez demain ou contactez l’école.',
    'child_request_invalid':
        'Vérifiez le nom de l’enfant et votre lien avec lui.',
    'student_required': 'Choisissez un élève déjà inscrit dans l’école.',
    'already_linked': 'Ce parent est déjà relié à cet élève.',
    'justification_invalid': 'Écrivez une raison de 3 à 500 lettres.',
    'nothing_to_justify': 'Il n’y a plus rien à justifier ce jour-là.',
    'account_not_active': 'Ce compte est en pause ou en cours de suppression.',
    'Forbidden': 'Vous n’avez pas ce droit.',
  }.entries) {
    if (text.contains(entry.key)) return entry.value;
  }
  return 'Action impossible. Vérifiez la connexion et réessayez.';
}

DateTime? _date(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toLocal();

String _short(DateTime day) =>
    '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}';

String _points(Object? value) {
  final number = num.tryParse(value?.toString() ?? '');
  if (number == null) return '—';
  final text = number.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return text.replaceFirst('.', ',');
}

/// Espace du parent : un enfant à la fois, en lecture, plus deux gestes
/// (justifier une absence, signer un bulletin).
class ParentOverview extends StatefulWidget {
  const ParentOverview({
    super.key,
    required this.links,
    required this.classes,
    required this.enrollments,
    required this.items,
    required this.submissions,
    required this.attendance,
    required this.reports,
    required this.terms,
    required this.nameFor,
    required this.onOpenItem,
    required this.onJustify,
    required this.onSign,
    required this.onDownload,
    required this.onContact,
    required this.onRemove,
    this.fees = const [],
    this.feePayments = const [],
    this.feesFor,
    this.now,
    this.life,
  });

  final List<ParentRow> links, classes, enrollments, items, submissions;
  final List<ParentRow> attendance, reports, terms, fees, feePayments;

  /// Les frais d'un enfant, toutes années comprises ; sinon, calculés ici.
  final List<FeeState> Function(String child)? feesFor;
  final String Function(String) nameFor;
  final ValueChanged<ParentRow> onOpenItem, onJustify, onSign, onDownload;
  final ValueChanged<ParentRow> onRemove;
  final ValueChanged<String> onContact;
  final DateTime? now;

  /// La vie de l'enfant : félicitations, journée et fiche santé.
  final Widget Function(String child, String name)? life;

  @override
  State<ParentOverview> createState() => _ParentOverviewState();
}

class _ParentOverviewState extends State<ParentOverview> {
  String? _child;

  static const _accent = Nuit.aqua;

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
    ),
  );

  Widget _card(Widget child) =>
      Card(margin: const EdgeInsets.only(bottom: 10), child: child);

  Widget _figure(String value, String label) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Nuit.fort,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Nuit.fort70, fontSize: 12),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final links = widget.links.where((l) => l['status'] == 'accepted').toList();
    if (links.isEmpty) {
      return _card(
        const ListTile(
          leading: Icon(Icons.family_restroom_outlined),
          title: Text('Aucun enfant relié'),
          subtitle: Text('L’école doit d’abord valider votre demande.'),
        ),
      );
    }
    final link = links.firstWhere(
      (l) => l['student_id'] == _child,
      orElse: () => links.first,
    );
    final child = link['student_id'].toString();
    String childName(ParentRow l) {
      final name = widget.nameFor(l['student_id'].toString());
      return name == l['student_id'] ? l['child_name'].toString() : name;
    }

    final now = widget.now ?? DateTime.now();
    final classIds = {
      for (final e in widget.enrollments)
        if (e['user_id'] == child) e['class_id'],
    };
    final classNames = [
      for (final c in widget.classes)
        if (classIds.contains(c['id'])) c['name'].toString(),
    ];
    final attendance =
        widget.attendance.where((r) => r['student_id'] == child).toList()
          ..sort((a, b) => b['day'].toString().compareTo(a['day'].toString()));
    final present = attendance.where((r) => r['status'] != 'absent').length;
    final missed = attendance.where((r) => r['status'] != 'present').toList();
    final toJustify = missed
        .where((r) => (r['justification'] ?? '').toString().trim().isEmpty)
        .length;
    final submissions = {
      for (final s in widget.submissions)
        if (s['student_id'] == child) s['item_id']: s,
    };
    final items = widget.items.where(
      (i) => i['published'] == true && classIds.contains(i['class_id']),
    );
    final homework = items.where((i) => i['kind'] == 'assignment').toList()
      ..sort((a, b) {
        final first = _date(a['due_at']) ?? _date(a['created_at']) ?? now;
        final second = _date(b['due_at']) ?? _date(b['created_at']) ?? now;
        return second.compareTo(first);
      });
    final waiting = homework.where((i) {
      final due = _date(i['due_at']);
      return submissions[i['id']] == null && (due == null || due.isAfter(now));
    }).length;
    final upcoming =
        items.where((i) {
          final start = _date(i['starts_at']);
          return i['kind'] == 'timetable' &&
              start != null &&
              start.isAfter(now);
        }).toList()..sort(
          (a, b) => _date(a['starts_at'])!.compareTo(_date(b['starts_at'])!),
        );
    final reports = widget.reports
        .where((r) => r['student_id'] == child && r['published'] == true)
        .toList();
    String term(ParentRow r) =>
        widget.terms
            .where((t) => t['id'] == r['term_id'])
            .map((t) => t['name'].toString())
            .firstOrNull ??
        'Bulletin';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Mes enfants',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        if (links.length > 1)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final l in links)
                ChoiceChip(
                  label: Text(childName(l)),
                  selected: l['student_id'] == child,
                  onSelected: (_) =>
                      setState(() => _child = l['student_id'].toString()),
                ),
            ],
          ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6D28D9), Color(0xFFBE185D)],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                childName(link),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                classNames.isEmpty
                    ? 'Pas encore de classe'
                    : 'Classe · ${classNames.join(', ')}',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _figure(
                    attendance.isEmpty
                        ? '—'
                        : '${(present * 100 / attendance.length).round()} %',
                    'Présence',
                  ),
                  _figure('$waiting', 'Devoirs à rendre'),
                  _figure('$toJustify', 'À justifier'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (upcoming.isNotEmpty)
          _card(
            ListTile(
              leading: const Icon(Icons.event_outlined, color: _accent),
              title: const Text('Prochain cours'),
              subtitle: Text(() {
                final start = _date(upcoming.first['starts_at'])!;
                return '${upcoming.first['title']} · ${_short(start)} à ${start.hour} h ${start.minute.toString().padLeft(2, '0')}';
              }()),
              onTap: () => widget.onOpenItem(upcoming.first),
            ),
          ),
        if (widget.life != null) widget.life!(child, childName(link)),
        _title('Absences et retards'),
        if (missed.isEmpty)
          _card(
            ListTile(
              leading: const Icon(Icons.check_circle_outline, color: _accent),
              title: Text(
                attendance.isEmpty
                    ? 'Aucune présence enregistrée'
                    : 'Aucune absence ni retard',
              ),
            ),
          ),
        for (final r in missed.take(20))
          _card(
            ListTile(
              leading: Icon(
                r['status'] == 'late'
                    ? Icons.schedule_outlined
                    : Icons.event_busy_outlined,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                '${r['status'] == 'late' ? 'Retard' : 'Absence'} · ${_short(DateTime.parse(r['day'].toString()))}',
              ),
              subtitle: Text(
                (r['justification'] ?? '').toString().trim().isEmpty
                    ? 'Pas encore justifié'
                    : '${r['justified_by'] == null ? 'Noté par l’école' : 'Justifié par le parent'} : ${r['justification']}',
              ),
              trailing: (r['justification'] ?? '').toString().trim().isEmpty
                  ? FilledButton.tonal(
                      onPressed: () => widget.onJustify(r),
                      child: const Text('Justifier'),
                    )
                  : null,
            ),
          ),
        _title('Devoirs'),
        if (homework.isEmpty)
          _card(const ListTile(title: Text('Aucun devoir publié'))),
        for (final i in homework.take(20))
          _card(
            Builder(
              builder: (context) {
                final submission = submissions[i['id']];
                final due = _date(i['due_at']);
                final state = submission == null
                    ? due != null && due.isBefore(now)
                          ? 'Non rendu'
                          : 'À rendre'
                    : submission['score'] == null
                    ? 'Rendu, pas encore corrigé'
                    : 'Note : ${_points(submission['score'])} / ${_points(i['max_points'])}';
                final feedback = (submission?['feedback'] ?? '').toString();
                return ListTile(
                  leading: Icon(
                    submission == null
                        ? Icons.assignment_outlined
                        : Icons.assignment_turned_in_outlined,
                    color: _accent,
                  ),
                  title: Text(i['title'].toString()),
                  subtitle: Text(
                    [
                      due == null ? state : '$state · pour le ${_short(due)}',
                      if (feedback.isNotEmpty) feedback,
                    ].join('\n'),
                  ),
                  onTap: () => widget.onOpenItem(i),
                );
              },
            ),
          ),
        _title('Bulletins'),
        if (reports.isEmpty)
          _card(const ListTile(title: Text('Aucun bulletin publié'))),
        for (final r in reports)
          _card(
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    term(r),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text((r['summary'] ?? '').toString()),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => widget.onDownload(r),
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Télécharger'),
                      ),
                      if (r['signed_at'] == null)
                        FilledButton.icon(
                          onPressed: () => widget.onSign(r),
                          icon: const Icon(Icons.draw_outlined),
                          label: const Text('Signer'),
                        )
                      else
                        Text(
                          'Signé le ${_short(_date(r['signed_at']) ?? now)}',
                          style: const TextStyle(
                            color: _accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        _title('Frais scolaires'),
        FeeList(
          states:
              widget.feesFor?.call(child) ??
              feesOf(
                child,
                fees: widget.fees,
                payments: widget.feePayments,
                enrollments: widget.enrollments,
                now: now,
              ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => widget.onContact(child),
          icon: const Icon(Icons.chat_bubble_outline),
          label: const Text('Écrire à l’école'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Les messages privés de votre enfant ne sont pas visibles ici. Il sait que vous suivez son école.',
          style: TextStyle(fontSize: 13),
        ),
        TextButton(
          onPressed: () => widget.onRemove(link),
          child: Text('Ne plus suivre ${childName(link)}'),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

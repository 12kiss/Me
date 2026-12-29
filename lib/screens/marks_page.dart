import '../ui.dart';

import '../services/campus.dart';
import '../services/grades.dart';
import '../widgets/nuit.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show shownDay;

/// Moyenne sur 20 : un absent compte zéro, un dispensé ne compte pas.
double? averageOfMarks(Iterable<Line> marks) {
  num got = 0, all = 0;
  for (final m in marks) {
    if (m['status'] == 'excused') continue;
    got += num.tryParse('${m['score']}') ?? 0;
    all += num.tryParse('${m['max_points']}') ?? 0;
  }
  return all == 0 ? null : got / all * 20;
}

/// Les notes d'un élève, par période puis par matière.
class MarksPage extends StatefulWidget {
  const MarksPage({
    super.key,
    required this.grades,
    required this.student,
    required this.title,
  });
  final Grades grades;
  final String student, title;

  @override
  State<MarksPage> createState() => _MarksPageState();
}

class _MarksPageState extends State<MarksPage> with SchoolReads {
  List<Line> _marks = [];
  String? _term;

  @override
  Future<void> read() async {
    _marks = await widget.grades.marks(widget.student);
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: widget.title,
    child: state(() {
      if (_marks.isEmpty) {
        return const SchoolEmpty(
          Icons.bar_chart_rounded,
          'Pas encore de note',
          'Les notes arrivent ici dès que le professeur les donne.',
        );
      }
      final terms = <String, String>{
        for (final m in _marks) '${m['term_id']}': '${m['term'] ?? 'Autres'}',
      };
      final term = terms.containsKey(_term) ? _term! : terms.keys.first;
      final subjects = <String, List<Line>>{};
      for (final m in _marks.where((m) => '${m['term_id']}' == term)) {
        (subjects['${m['subject']}'] ??= []).add(m);
      }
      final names = subjects.keys.toList()..sort();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (terms.length > 1)
            Wrap(
              spacing: 8,
              children: [
                for (final t in terms.entries)
                  ChoiceChip(
                    label: Text.user(t.value),
                    selected: t.key == term,
                    onSelected: (_) => setState(() => _term = t.key),
                  ),
              ],
            ),
          const SizedBox(height: 10),
          for (final name in names)
            SpacePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text.user(
                          name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text.user(
                        switch (averageOfMarks(subjects[name]!)) {
                          null => '—',
                          final a => '${markLabel(a)}/20',
                        },
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Nuit.aqua,
                        ),
                      ),
                    ],
                  ),
                  for (final m in subjects[name]!) _mark(m),
                ],
              ),
            ),
        ],
      );
    }),
  );

  Widget _mark(Line m) {
    final day = DateTime.tryParse('${m['held_on']}');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.user('${m['title']}'),
                Text(
                  [
                    tr(assessmentKinds[m['kind']] ?? ''),
                    if (day != null) shownDay(day),
                  ].join(' · '),
                  style: const TextStyle(color: Nuit.soft, fontSize: 13),
                ),
                if ('${m['comment'] ?? ''}'.isNotEmpty)
                  Text.user(
                    '« ${m['comment']} »',
                    style: const TextStyle(
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(switch (m['status']) {
            'absent' => 'Absent : zéro',
            'excused' => 'Dispensé',
            _ => '${points(m['score'])} / ${points(m['max_points'])}',
          }, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

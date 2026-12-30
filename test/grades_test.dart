import 'package:colombe/screens/gradebook_page.dart';
import 'package:colombe/screens/marks_page.dart';
import 'package:colombe/screens/results_page.dart';
import 'package:colombe/screens/roll_page.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/grades.dart';
import 'package:colombe/services/report_pdf.dart';
import 'package:colombe/widgets/report_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _names = {'a': 'Amani Exemple', 'b': 'Baraka Exemple', 'c': 'Chance'};

class _Grades extends Grades {
  _Grades({this.open = true}) : super('e');
  final bool open;
  final sent = <Object?>[];
  bool refuse = false;

  void _keep(Object? what) {
    if (refuse) throw Exception('term_closed');
    sent.add(what);
  }

  @override
  Future<Line> desk() async => {
    'admin': true,
    'today': '2026-12-29',
    'terms': [
      {
        'id': 't1',
        'name': 'Trimestre 1',
        'year_id': 'y',
        'starts_on': '2026-09-01',
        'ends_on': '2026-12-10',
        'closed_at': null,
      },
      {
        'id': 't2',
        'name': 'Trimestre 2',
        'year_id': 'y',
        'starts_on': '2026-12-11',
        'ends_on': '2027-03-22',
        'closed_at': null,
      },
      {
        'id': 't3',
        'name': 'Trimestre 3',
        'year_id': 'y',
        'starts_on': '2027-03-23',
        'ends_on': '2027-07-02',
        'closed_at': null,
      },
    ],
    'classes': [
      {
        'id': 'k',
        'name': '7e éducation de base',
        'year_id': 'y',
        'year': '2026-2027',
        'current': true,
        'results': true,
        'roll': true,
        'called': false,
        'subjects': [
          {'id': 's', 'name': 'Mathématiques'},
        ],
      },
    ],
    'teachers': <Line>[],
  };

  @override
  Future<Line> book(String klass, String subject, String term) async {
    sent.add('livre $term');
    return {
      'open': open,
      'work_max': 20,
      'exam_max': 40,
      'pupils': [
        for (final n in _names.entries) {'id': n.key, 'name': n.value},
      ],
      'assessments': [
        {
          'id': 'i',
          'kind': 'quiz',
          'title': 'Interrogation 1',
          'held_on': '2026-12-15',
          'max_points': 10,
          'published': true,
          'homework': false,
          'marks': {
            'a': {'status': 'graded', 'score': 7.5, 'comment': ''},
          },
          'handed': <String>[],
        },
      ],
      'remarks': <String, dynamic>{},
    };
  }

  @override
  Future<void> saveMarks(
    String assessment,
    List<Line> rows, [
    String label = '',
  ]) async => _keep(rows);
  @override
  Future<Line> roll(String klass, String day) async => {
    'taken_at': null,
    'pupils': [
      for (final n in _names.entries)
        {
          'id': n.key,
          'name': n.value,
          'status': null,
          'reason': null,
          'justified': false,
        },
    ],
  };
  @override
  Future<void> saveRoll(
    String klass,
    String day,
    List<Line> rows, [
    String label = '',
  ]) async => _keep([for (final r in rows) '${r['student']} ${r['status']}']);
  @override
  Future<void> publish(String klass, String term) async =>
      _keep('publier $term');
  @override
  Future<Line> results(String klass, String term) async => {
    'closed': !open,
    'pupils': [
      for (final (i, n) in _names.entries.indexed)
        {
          'id': n.key,
          'name': n.value,
          'total': 90 - i * 30,
          'total_max': 120,
          'percent': (90 - i * 30) / 1.2,
          'rank': i + 1,
          'class_size': 3,
          'mention': 'Bien',
          'missing': i == 2 ? 1 : 0,
          'present': 40,
          'late': 2,
          'absent': 3,
          'justified': 1,
          'conduct': null,
          'remark': '',
          'report': null,
          'changed': false,
          'lines': _lines,
        },
    ],
  };
  @override
  Future<List<Line>> marks(String student) async => [
    {
      'subject': 'Mathématiques',
      'term_id': 't2',
      'term': 'Trimestre 2',
      'kind': 'quiz',
      'title': 'Interrogation 1',
      'held_on': '2026-12-15',
      'max_points': 10,
      'status': 'graded',
      'score': 7.5,
      'comment': 'Bon travail',
    },
    {
      'subject': 'Mathématiques',
      'term_id': 't2',
      'term': 'Trimestre 2',
      'kind': 'oral',
      'title': 'Oral',
      'held_on': '2026-12-16',
      'max_points': 10,
      'status': 'excused',
      'score': null,
      'comment': '',
    },
  ];
}

const _lines = <Line>[
  {
    'subject': 'Mathématiques appliquées à la géométrie',
    'work_score': 32,
    'work_max': 40,
    'exam_score': 60,
    'exam_max': 80,
    'total': 92,
    'total_max': 120,
    'percent': 76.67,
    'class_percent': 51.48,
    'remark': 'Continue ainsi',
  },
  {'subject': 'Français', 'total': null, 'total_max': null},
];

Future<void> _open(
  WidgetTester tester,
  Widget page, {
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: page));
  await tester.pumpAndSettle();
}

void main() {
  test('les notes se lisent et s’écrivent sans erreur', () {
    expect(points(12.5), '12,5');
    expect(points(33.33), '33,33');
    expect(points(120), '120');
    expect(points('20.00'), '20');
    expect(points(null), '—');
    expect(readMark('7,5', 10), 7.5);
    expect(readMark('11', 10), isNull);
    expect(readMark('-1', 10), isNull);
    expect(
      averageOfMarks([
        {'status': 'graded', 'score': 8, 'max_points': 10},
        {'status': 'absent', 'score': null, 'max_points': 10},
        {'status': 'excused', 'score': null, 'max_points': 40},
      ]),
      8,
    );
    expect(averageOfMarks(const []), isNull);
  });

  testWidgets('le professeur cote toute la classe', (tester) async {
    final grades = _Grades();
    await _open(tester, GradebookPage(grades: grades));
    expect(grades.sent, ['livre t2']);
    await tester.ensureVisible(find.text('Interrogation 1'));
    await tester.tap(find.text('Interrogation 1'));
    await tester.pumpAndSettle();
    expect(find.text('7,5'), findsOneWidget);
    expect(find.textContaining('Enregistrer'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('note b')), '12');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer (1)'));
    await tester.pumpAndSettle();
    expect(grades.sent, ['livre t2']);
    await tester.enterText(find.byKey(const ValueKey('note b')), '9,25');
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Absent : zéro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer (2)'));
    await tester.pumpAndSettle();
    expect(grades.sent.last, [
      {'student': 'b', 'status': 'graded', 'score': 9.25, 'comment': ''},
      {'student': 'c', 'status': 'absent', 'comment': ''},
    ]);
    expect(find.textContaining('Enregistrer ('), findsNothing);
  });

  testWidgets('une note tapée n’est pas perdue par accident', (tester) async {
    final grades = _Grades()..refuse = true;
    await _open(tester, GradebookPage(grades: grades));
    await tester.ensureVisible(find.text('Interrogation 1'));
    await tester.tap(find.text('Interrogation 1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('note b')), '5');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('clôturée'), findsWidgets);
    expect(find.text('Enregistrer (1)'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Quitter sans enregistrer ?'), findsOneWidget);
    await tester.tap(find.text('Rester'));
    await tester.pumpAndSettle();
    expect(find.text('Enregistrer (1)'), findsOneWidget);
  });

  testWidgets('période clôturée : on lit seulement', (tester) async {
    await _open(tester, GradebookPage(grades: _Grades(open: false)));
    expect(find.text('Période clôturée'), findsOneWidget);
    expect(find.text('Nouvelle épreuve'), findsNothing);
  });

  testWidgets('l’appel : toucher seulement les absents', (tester) async {
    final grades = _Grades();
    await _open(tester, RollPage(grades: grades));
    expect(find.text('3 présents · 0 en retard · 0 absents'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('absent b')));
    await tester.tap(find.byKey(const ValueKey('late c')));
    await tester.pumpAndSettle();
    expect(find.text('1 présents · 1 en retard · 1 absents'), findsOneWidget);
    await tester.tap(find.text('Enregistrer l’appel'));
    await tester.pumpAndSettle();
    expect(grades.sent.last, ['a present', 'b absent', 'c late']);
  });

  testWidgets('la direction voit les places, les manques, et publie', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 1100.0]) {
      final grades = _Grades();
      await _open(tester, ResultsPage(grades: grades), width: width);
      expect(find.text('Notes manquantes : 1 élève(s)'), findsOneWidget);
      expect(find.text('75 %'), findsOneWidget);
      await tester.ensureVisible(find.text('Publier les bulletins'));
      await tester.tap(find.text('Publier les bulletins'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publier'));
      await tester.pumpAndSettle();
      expect(grades.sent, ['publier t2']);
      await tester.ensureVisible(find.text('Amani Exemple'));
      await tester.tap(find.text('Amani Exemple'));
      await tester.pumpAndSettle();
      expect(find.byType(ReportTable), findsOneWidget);
      expect(find.text('Aucune note'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('l’élève lit ses notes', (tester) async {
    await _open(
      tester,
      MarksPage(grades: _Grades(), student: 'a', title: 'Mes notes'),
      width: 320,
    );
    expect(find.text('15/20'), findsOneWidget);
    expect(find.text('7,5 / 10'), findsOneWidget);
    expect(find.text('Dispensé'), findsOneWidget);
  });

  test('toute la classe s’imprime dans un seul fichier', () async {
    ReportSheet sheet(int n) => ReportSheet(
      school: 'Institut Exemple',
      address: 'Bunia, Ituri',
      student: 'Élève $n',
      summary: 'Points obtenus : 92 / 120 · Moyenne : 76,67 % · Place : $n / 3',
      validated: '20/12/2026',
      conduct: 'Très bonne',
      remark: 'Élève sérieux',
      lines: [
        for (var i = 0; i < 14; i++)
          (
            subject: 'Matière $i',
            work: '32 / 40',
            exam: '60 / 80',
            total: '92 / 120',
            percent: '76,67',
            average: '51,48',
            remark: 'Continue ainsi',
          ),
      ],
      totals: (
        subject: 'Total',
        work: '',
        exam: '',
        total: '92 / 120',
        percent: '76,67',
        average: '',
        remark: 'Bien',
      ),
    );
    final one = await reportPdf(sheet(1));
    final all = await reportsPdf([sheet(1), sheet(2), sheet(3)]);
    expect(String.fromCharCodes(one.take(4)), '%PDF');
    expect(all.length, greaterThan(one.length));
  });
}

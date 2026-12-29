import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:colombe/screens/documents_page.dart';
import 'package:colombe/screens/fee_page.dart';
import 'package:colombe/screens/finance_page.dart';
import 'package:colombe/screens/stats_page.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/every_row.dart';
import 'package:colombe/services/finance.dart';
import 'package:colombe/services/grades.dart';
import 'package:colombe/services/registry.dart';
import 'package:colombe/services/school_docs_pdf.dart';
import 'package:colombe/services/school_plan.dart';
import 'package:colombe/services/xlsx.dart';
import 'package:colombe/widgets/fee_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Finance extends Finance {
  _Finance({this.admin = true, this.pupils = 2}) : super('e');
  final bool admin;
  final int pupils;
  final sent = <Object?>[];

  @override
  Future<Line> book(
    String fee, {
    String query = '',
    String state = 'all',
    int offset = 0,
  }) async => {
    'admin': admin,
    'pupils': pupils,
    'expected': 100 * pupils,
    'paid': 60,
    'left': 100 * pupils - 60,
    'late': 1,
    'found': pupils,
    'rows': [
      for (var i = offset; i < pupils && i < offset + 50; i++)
        {
          'id': 'p$i',
          'name': 'Élève $i',
          'class': '7e',
          'discount': 0,
          'reason': '',
          'paid': i == 0 ? 60 : 0,
          'left': i == 0 ? 40 : 100,
          'late': i == 1,
          'payments': <Line>[],
        },
    ],
  };
  @override
  Future<void> pay(
    String id,
    String fee,
    String student,
    num amount,
    String method,
  ) async => sent.add((student, amount, method));
  @override
  Future<void> discount(
    String fee,
    String student,
    num amount,
    String why,
  ) async => sent.add((student, amount, why));
  @override
  Future<Line> overview(String from, String to) async => {
    'admin': admin,
    'currencies': [
      {
        'currency': 'USD',
        'cash': 1250.5,
        'fees': 900,
        'income': 0,
        'expense': 45,
        'salary': 200,
        'left': 300,
        'late': 120,
        'late_pupils': 3,
        'discount': 30,
      },
    ],
    'moves': [
      {
        'id': 'm',
        'kind': 'expense',
        'label': 'Craies',
        'amount': 45,
        'currency': 'USD',
        'method': 'cash',
        'day': '2026-12-28',
        'can_cancel': true,
      },
    ],
    'count': 1,
  };
  @override
  Future<void> saveCash(Line values) async =>
      sent.add((values['p_kind'], values['p_label'], values['p_amount']));
  @override
  Future<Line> late(String? klass, int offset) async => {
    'count': 1,
    'rows': [
      {
        'id': 'p1',
        'name': 'Baraka Exemple',
        'class': '7e',
        'since': '2026-11-30',
        'owed': {'USD': 70, 'CDF': 5000},
        'reached': true,
      },
    ],
  };
  @override
  Future<int> remind({String? klass, String? student}) async {
    sent.add('rappel ${student ?? 'tous'}');
    return 1;
  }

  @override
  Future<List<Line>> salaries(String month) async => [
    {
      'id': 't',
      'name': 'Prof Exemple',
      'role': 'teacher',
      'amount': 200,
      'currency': 'USD',
      'paid': {'USD': 50},
    },
  ];
  @override
  Future<Line> stats() async => {
    'year': '2026-2027',
    'term': 'T1',
    'pupils': {'all': 40, 'girls': 21, 'boys': 19, 'parents': 10},
    'staff': 6,
    'homework': {'given': 3, 'copies': 60, 'waiting': 4},
    'classes': [
      {
        'name': '7e',
        'pupils': 40,
        'girls': 21,
        'presence': 92.5,
        'average': 61,
        'passed': 80,
      },
    ],
    'weeks': [
      {'week': '2026-12-21', 'presence': 91},
    ],
    'subjects': [
      {'name': 'Maths', 'average': 55.5},
    ],
    'fees': [
      {'currency': 'USD', 'expected': 200, 'paid': 50},
    ],
  };
}

class _Registry extends Registry {
  const _Registry() : super('e');
  @override
  Future<Line> people() async => {
    'manage': true,
    'admin': true,
    'people': [
      {
        'id': 'a',
        'name': 'Amani Exemple',
        'role': 'student',
        'sex': 'F',
        'born_on': '2014-03-02',
        'number': '26-0001',
        'account': false,
        'classes': ['k'],
      },
    ],
  };
  @override
  Future<Line> identity() async => {
    'name': 'Institut Exemple',
    'address': 'Bunia',
  };
}

class _Plan extends SchoolPlan {
  const _Plan() : super('e');
  @override
  Future<Line> yearEnd(String klass) async => {
    'pupils': [
      {
        'name': 'Amani Exemple',
        'rank': 1,
        'total': 60,
        'total_max': 100,
        'percent': 60,
      },
    ],
  };
}

Future<void> _open(WidgetTester tester, Widget page, double width) async {
  tester.view.physicalSize = Size(width, 1700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: page));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

const _fee = {
  'id': 'f',
  'title': 'Minerval',
  'amount': 100,
  'currency': 'USD',
  'due_on': '2026-12-20',
};

void main() {
  test('les longues tables se lisent jusqu’au bout', () async {
    final asked = <(int, int)>[];
    final rows = await everyRow((from, to) async {
      asked.add((from, to));
      return [
        for (var i = from; i <= to && i < 2300; i++) {'n': i},
      ];
    });
    expect(rows.length, 2300);
    expect(asked, [(0, 999), (1000, 1999), (2000, 2999)]);
    expect(packs([1, 2, 3, 4, 5], 2).toList(), [
      [1, 2],
      [3, 4],
      [5],
    ]);
  });

  test('une réduction et l’année changent ce qui reste à payer', () {
    List<FeeState> of(List<FeeRow> classes) => feesOf(
      'a',
      now: DateTime(2027, 1, 4),
      fees: [
        {..._fee, 'year_id': 'y1'},
        {..._fee, 'id': 'g', 'year_id': 'y2'},
      ],
      payments: const [
        {'fee_id': 'f', 'student_id': 'a', 'amount': 50},
      ],
      discounts: const [
        {'fee_id': 'f', 'student_id': 'a', 'amount': 30},
      ],
      enrollments: const [
        {'user_id': 'a', 'class_id': 'k'},
      ],
      classRows: classes,
    );
    final mine = of(const [
      {'id': 'k', 'year_id': 'y1'},
    ]);
    expect(mine.single.left, 20);
    expect(mine.single.discount, 30);
    expect(mine.single.late, true);
    expect(of(const []).length, 2);
  });

  test('le fichier Excel garde les nombres et jamais de formule', () {
    final bytes = xlsx('Caisse: 7e/A', [
      ['Nom', 'Somme'],
      ['=1+1 & <b>', 12.5],
    ]);
    final text = latin1.decode(bytes);
    expect(text.startsWith('PK'), true);
    expect(text, contains('xl/worksheets/sheet1.xml'));
    expect(text, contains('<v>12.5</v>'));
    expect(text, contains('=1+1 &amp; &lt;b&gt;'));
    expect(text, isNot(contains('<f>')));
  });

  test('les papiers se fabriquent, même pour une longue liste', () async {
    const head = (
      name: 'Institut d’Exemple',
      motto: '',
      address: 'Bunia',
      approval: '',
      logo: null,
      stamp: null,
    );
    final made = [
      await cardsPdf((
        head,
        '2026-2027',
        [
          for (var i = 0; i < 19; i++)
            (
              name: 'Élève $i',
              number: '26-000$i',
              klass: '7e',
              born: '',
              photo: null,
            ),
        ],
      )),
      await attestationPdf((
        head,
        title: 'Attestation',
        body: 'La direction de l’Institut d’Exemple atteste que Amani Exemple, née le 02/03/2014, matricule 26-0001, fréquente régulièrement la classe de 7e pendant l’année scolaire 2026-2027.',
        made: 'Fait à Bunia',
      )),
      await tablePdf((
        head,
        title: 'Liste',
        note: 'Crédits validés : 6 sur 12',
        columns: ['N°', 'Nom'],
        widths: <double>[1, 4],
        rows: [
          for (var i = 0; i < 1200; i++) ['$i', 'Élève $i'],
        ],
      )),
    ];
    for (final (i, bytes) in made.indexed) {
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      if (Platform.environment['CI'] == 'true') {
        File('build/papier$i.pdf')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes);
      }
    }
  });

  testWidgets('la caisse note un paiement et la direction une réduction', (
    tester,
  ) async {
    for (final width in [320.0, 1000.0]) {
      final finance = _Finance();
      await _open(tester, FeePage(fee: _fee, finance: finance), width);
      expect(find.text('60 USD reçus'), findsOneWidget);
      await _tap(tester, find.text('Élève 0'));
      await _tap(tester, find.text('Noter un paiement'));
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(finance.sent.single, ('p0', 40, 'cash'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Réduction'));
      await tester.enterText(find.byType(TextFormField).first, '10');
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(finance.sent.last, ('p0', 10, ''));
    }
    await _open(
      tester,
      FeePage(fee: _fee, finance: _Finance(pupils: 130)),
      390,
    );
    expect(find.text('Voir la suite (80)'), findsOneWidget);
    await _tap(tester, find.text('Voir la suite (80)'));
    expect(find.text('Voir la suite (30)'), findsOneWidget);
  });

  testWidgets('les finances : caisse, retards et salaires', (tester) async {
    for (final width in [320.0, 1100.0]) {
      final finance = _Finance();
      await _open(
        tester,
        FinancePage(finance: finance, now: () => DateTime(2026, 12, 29)),
        width,
      );
      expect(find.text('1250,50 USD'), findsOneWidget);
      expect(find.text('−45 USD'), findsOneWidget);
      await _tap(tester, find.text('Noter une dépense'));
      await tester.enterText(find.byType(TextFormField).at(0), 'Encre');
      await tester.enterText(find.byType(TextFormField).at(1), '12,5');
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(finance.sent.single, ('expense', 'Encre', 12.5));
      await _tap(tester, find.text('Retards'));
      expect(find.textContaining('70 USD · 5000 CDF'), findsOneWidget);
      await _tap(tester, find.byTooltip('Rappeler'));
      expect(finance.sent.last, 'rappel p1');
      await _tap(tester, find.text('Salaires').last);
      expect(find.textContaining('payé 50 USD'), findsOneWidget);
      await _tap(tester, find.text('Prof Exemple'));
      await _tap(tester, find.text('Noter un paiement'));
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(finance.sent.last, ('salary', '', 150));
    }
    await _open(tester, FinancePage(finance: _Finance(admin: false)), 390);
    expect(find.widgetWithText(ChoiceChip, 'Salaires'), findsNothing);
  });

  testWidgets('les statistiques montrent des chiffres vrais', (tester) async {
    for (final width in [320.0, 1100.0]) {
      await _open(tester, StatsPage(finance: _Finance()), width);
      expect(find.text('40'), findsOneWidget);
      expect(find.text('55,5 %'), findsOneWidget);
      expect(find.text('50 USD / 200 USD'), findsOneWidget);
    }
  });

  testWidgets('la direction sort les papiers d’une classe', (tester) async {
    for (final width in [320.0, 1000.0]) {
      final made = <String>[];
      await _open(
        tester,
        DocumentsPage(
          registry: const _Registry(),
          grades: const Grades('e'),
          plan: const _Plan(),
          classes: const [
            {'id': 'k', 'name': '7e'},
          ],
          year: '2026-2027',
          save: (String name, Uint8List bytes, String type) async =>
              made.add(name),
        ),
        width,
      );
      expect(find.text('1 élève(s) dans cette classe'), findsOneWidget);
      await _tap(tester, find.text('Liste dans Excel'));
      expect(made, ['liste 7e.xlsx']);
      await _tap(tester, find.text('Palmarès dans Excel'));
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(made.last, 'palmares 7e.xlsx');
    }
  });
}

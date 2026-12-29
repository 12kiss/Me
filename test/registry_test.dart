import 'package:colombe/screens/people_page.dart';
import 'package:colombe/services/access_pdf.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Registry extends Registry {
  _Registry({this.manage = true, this.admin = true}) : super('e');
  final bool manage, admin;
  final sent = <Object?>[];

  @override
  Future<Line> people() async => {
    'manage': manage,
    'admin': admin,
    'people': [
      {
        'id': 'a',
        'name': 'Amani Kambale Exemple',
        'role': 'student',
        'account': false,
        'number': manage ? '26-0001' : null,
        'sex': 'M',
        'classes': ['k'],
      },
      {
        'id': 'b',
        'name': 'Baraka Exemple',
        'role': 'student',
        'account': true,
        'number': manage ? '26-0002' : null,
        'classes': <String>[],
      },
      {
        'id': 'p',
        'name': 'Prof Exemple',
        'role': 'teacher',
        'account': true,
        'classes': <String>[],
      },
      {
        'id': 'f',
        'name': 'Ancien Exemple',
        'role': 'former',
        'left_role': 'student',
        'account': true,
        'classes': <String>[],
      },
    ],
  };
  @override
  Future<List<Line>> classes() async => [
    {'id': 'k', 'name': '7e éducation de base'},
    {'id': 'l', 'name': '8e éducation de base'},
  ];
  @override
  Future<Line> add(String klass, List<Line> rows) async {
    sent.add((klass, rows));
    return {'added': rows.length, 'already': <String>[]};
  }

  @override
  Future<void> leave(String user, String reason) async =>
      sent.add('départ $user');
  @override
  Future<List<Line>> codes(List<String> users, {bool renew = false}) async => [
    {
      'id': 'a',
      'name': 'Amani Kambale Exemple',
      'number': '26-0001',
      'pupil': 'ABCDEFGHJK',
      'parent': 'MNPQRSTUVW',
    },
  ];
}

Future<void> _open(WidgetTester tester, Registry registry, double width) async {
  tester.view.physicalSize = Size(width, 950);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      home: PeoplePage(registry: registry, school: 'Institut Exemple'),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('une liste collée se lit ligne par ligne', () {
    final list = readPupils(
      '1. Amani Kambale; M; 02/03/2014\n'
      'Baraka Neema\tF\t26-0044\n'
      '\n'
      '3) Chance\n'
      'Divine, 31/02/2015\n'
      '26-0050',
    );
    expect(list.rows, [
      {'name': 'Amani Kambale', 'sex': 'M', 'born_on': '2014-03-02'},
      {'name': 'Baraka Neema', 'sex': 'F', 'number': '26-0044'},
      {'name': 'Chance'},
    ]);
    expect(list.wrong, ['Divine, 31/02/2015', '26-0050']);
    expect(shownCode('ABCDEFGHJK'), 'ABCDE-FGHJK');
  });

  testWidgets('la direction inscrit, donne un code et ferme un accès', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 1100.0]) {
      final registry = _Registry();
      await _open(tester, registry, width);
      expect(find.text('2 personne(s)'), findsOneWidget);
      await tester.tap(find.text('Coller une liste'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('7e éducation de base').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, 'Chance\nDivine');
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inscrire'));
      await tester.pumpAndSettle();
      expect((registry.sent.single! as (String, List<Line>)).$2, [
        {'name': 'Chance'},
        {'name': 'Divine'},
      ]);
      await tester.ensureVisible(find.text('Amani Kambale Exemple'));
      await tester.tap(find.text('Amani Kambale Exemple'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Codes d’accès'));
      await tester.pumpAndSettle();
      expect(find.text('ABCDE-FGHJK'), findsOneWidget);
      expect(find.text('MNPQR-STUVW'), findsOneWidget);
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Amani Kambale Exemple'));
      await tester.tap(find.text('Amani Kambale Exemple'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Il quitte l’école'));
      await tester.tap(find.text('Il quitte l’école'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fermer l’accès'));
      await tester.pumpAndSettle();
      expect(registry.sent.last, 'départ a');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('un professeur lit, sans rien changer', (tester) async {
    await _open(tester, _Registry(manage: false, admin: false), 390);
    expect(find.text('Inscrire un élève'), findsNothing);
    expect(find.text('Partis'), findsNothing);
    await tester.tap(find.text('Amani Kambale Exemple'));
    await tester.pumpAndSettle();
    expect(find.text('Il quitte l’école'), findsNothing);
    expect(find.text('Codes d’accès'), findsNothing);
  });

  test('les codes d’une classe s’impriment', () async {
    final bytes = await accessPdf((
      'Institut Exemple',
      [
        for (var i = 0; i < 23; i++)
          (
            name: 'Élève $i',
            number: '26-00$i',
            klass: '7e',
            pupil: 'ABCDE-FGHJK',
            parent: 'MNPQR-STUVW',
          ),
      ],
    ));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}

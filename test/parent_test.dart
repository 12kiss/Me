import 'package:colombe/widgets/parent_overview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime(2026, 12, 24, 10);
  Future<List<String>> show(
    WidgetTester tester, {
    List<ParentRow>? links,
  }) async {
    final calls = <String>[];
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ParentOverview(
              now: now,
              links:
                  links ??
                  [
                    {
                      'id': 'l1',
                      'student_id': 'a',
                      'child_name': 'Amina K',
                      'status': 'accepted',
                    },
                    {
                      'id': 'l2',
                      'student_id': 'b',
                      'child_name': 'Samuel K',
                      'status': 'accepted',
                    },
                    {
                      'id': 'l3',
                      'student_id': null,
                      'child_name': 'Caché',
                      'status': 'pending',
                    },
                  ],
              classes: const [
                {'id': 'c1', 'name': '6e A'},
                {'id': 'c2', 'name': '3e B'},
              ],
              enrollments: const [
                {'user_id': 'a', 'class_id': 'c1'},
                {'user_id': 'b', 'class_id': 'c2'},
              ],
              items: const [
                {
                  'id': 'i1',
                  'kind': 'assignment',
                  'class_id': 'c1',
                  'title': 'Fractions',
                  'published': true,
                  'max_points': 20,
                },
                {
                  'id': 'i2',
                  'kind': 'assignment',
                  'class_id': 'c1',
                  'title': 'Rédaction',
                  'published': true,
                  'due_at': '2026-12-30T10:00:00',
                },
                {
                  'id': 'i3',
                  'kind': 'assignment',
                  'class_id': 'c2',
                  'title': 'Géométrie',
                  'published': true,
                },
                {
                  'id': 'i4',
                  'kind': 'assignment',
                  'class_id': 'c1',
                  'title': 'Brouillon',
                  'published': false,
                },
              ],
              submissions: const [
                {
                  'item_id': 'i1',
                  'student_id': 'a',
                  'score': 15.5,
                  'feedback': 'Très bien',
                },
              ],
              attendance: const [
                {
                  'student_id': 'a',
                  'class_id': 'c1',
                  'day': '2026-12-01',
                  'status': 'present',
                },
                {
                  'student_id': 'a',
                  'class_id': 'c1',
                  'day': '2026-12-02',
                  'status': 'absent',
                  'justification': '',
                },
                {
                  'student_id': 'b',
                  'class_id': 'c2',
                  'day': '2026-12-02',
                  'status': 'late',
                  'justification': 'Pluie',
                  'justified_by': 'p',
                },
              ],
              reports: const [
                {
                  'id': 'r1',
                  'student_id': 'a',
                  'term_id': 't',
                  'summary': 'Points obtenus : 15',
                  'published': true,
                },
                {
                  'id': 'r2',
                  'student_id': 'b',
                  'term_id': 't',
                  'summary': 'Autre',
                  'published': true,
                  'signed_at': '2026-12-20T10:00:00',
                },
              ],
              terms: const [
                {'id': 't', 'name': 'Trimestre 1'},
              ],
              nameFor: (id) => {'a': 'Amina'}[id] ?? id,
              onOpenItem: (r) => calls.add('ouvrir ${r['id']}'),
              onJustify: (r) => calls.add('justifier ${r['day']}'),
              onSign: (r) => calls.add('signer ${r['id']}'),
              onDownload: (r) => calls.add('pdf ${r['id']}'),
              onContact: (_) => calls.add('écrire'),
              onRemove: (r) => calls.add('retirer ${r['id']}'),
            ),
          ),
        ),
      ),
    );
    return calls;
  }

  testWidgets('le parent voit un enfant à la fois et peut agir', (
    tester,
  ) async {
    final calls = await show(tester);
    expect(find.text('Classe · 6e A'), findsOneWidget);
    expect(find.text('50 %'), findsOneWidget);
    expect(find.text('Note : 15,5 / 20\nTrès bien'), findsOneWidget);
    expect(find.text('À rendre · pour le 30/12'), findsOneWidget);
    expect(find.text('Géométrie'), findsNothing);
    expect(find.text('Brouillon'), findsNothing);
    expect(find.text('Caché'), findsNothing);
    await tester.tap(find.text('Justifier'));
    await tester.tap(find.text('Signer'));
    await tester.tap(find.text('Écrire à l’école'));
    expect(calls, ['justifier 2026-12-02', 'signer r1', 'écrire']);

    await tester.tap(find.text('Samuel K'));
    await tester.pump();
    expect(find.text('Classe · 3e B'), findsOneWidget);
    expect(find.text('Géométrie'), findsOneWidget);
    expect(find.text('Fractions'), findsNothing);
    expect(find.text('Justifié par le parent : Pluie'), findsOneWidget);
    expect(find.text('Signé le 20/12'), findsOneWidget);
    expect(find.text('Signer'), findsNothing);
  });

  testWidgets('sans validation, rien ne s’affiche', (tester) async {
    await show(tester, links: const []);
    expect(find.text('Aucun enfant relié'), findsOneWidget);
    expect(find.text('Fractions'), findsNothing);
  });

  test('les erreurs sont claires et ne montrent pas le texte technique', () {
    expect(parentError(Exception('already_linked')), contains('déjà relié'));
    expect(parentError(Exception('PGRST999')), isNot(contains('PGRST')));
  });
}

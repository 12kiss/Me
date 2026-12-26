import 'dart:typed_data';

import 'package:colombe/screens/about_page.dart';
import 'package:colombe/services/status_service.dart';
import 'package:colombe/widgets/student_life.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> show(WidgetTester t, Widget child) => t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  testWidgets('l’élève ne voit ni la discipline ni sa fiche santé', (t) async {
    await show(t, const StudentLife(school: 's', student: 'e', name: 'Lina'));
    expect(find.text('Félicitations'), findsOneWidget);
    expect(find.text('Santé et personnes autorisées'), findsNothing);
    await show(
      t,
      const StudentLife(school: 's', student: 'e', name: 'Lina', staff: true),
    );
    expect(find.text('Félicitations et discipline'), findsOneWidget);
    expect(find.text('Rempli par le parent'), findsOneWidget);
  });

  testWidgets('la journée se lit d’un coup d’œil', (t) async {
    await show(
      t,
      const NurseryCard(
        row: {
          'day': '2026-12-26',
          'arrived_at': '07:30:00',
          'left_at': '12:10:00',
          'left_with': 'Tante Rose',
          'meal': 'all',
          'nap_minutes': 60,
          'note': '',
        },
      ),
    );
    expect(find.text('Arrivée à 07 h 30'), findsOneWidget);
    expect(find.text('Départ à 12 h 10 avec Tante Rose'), findsOneWidget);
    expect(find.text('A bien mangé'), findsOneWidget);
  });

  testWidgets('sans accord du parent, pas de photo', (t) async {
    await show(
      t,
      const ChildCardView(
        card: {
          'allergies': 'Arachide',
          'health': '',
          'pickup': <String>[],
          'photos_ok': false,
          'updated_at': '2026-12-26T08:00:00Z',
        },
      ),
    );
    expect(find.text('Le parent n’a pas donné son accord'), findsOneWidget);
    expect(find.text('Personne n’est indiqué'), findsOneWidget);
  });

  testWidgets('la présentation ne montre ni numéro ni adresse', (t) async {
    await t.pumpWidget(const MaterialApp(home: AboutPage()));
    expect(find.text(creatorName), findsWidgets);
    expect(find.textContaining('+243'), findsNothing);
    expect(find.textContaining('@'), findsNothing);
  });

  test('le formulaire de contact vérifie les champs', () {
    expect(contactProblem('A', 'a@b.cd', 'Bonjour'), isNotNull);
    expect(contactProblem('Ana', 'a@b', 'Bonjour'), isNotNull);
    expect(contactProblem('Ana', 'a@b.cd', 'Bonjour'), isNull);
  });

  test('le format vidéo est lu dans le fichier', () {
    Uint8List file(String head) =>
        Uint8List.fromList([0, 0, 0, 20, ...head.codeUnits]);
    expect(videoType(file('ftypisom')), 'video/mp4');
    expect(videoType(file('ftypqt  ')), 'video/quicktime');
    expect(videoType(file('ID3 rien')), isNull);
  });
}

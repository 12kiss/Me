import 'package:colombe/screens/school_plan_page.dart';
import 'package:colombe/screens/school_wizard_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('l’année est partagée sans trou ni chevauchement', () {
    for (final count in [2, 3]) {
      final start = DateTime(2026, 9, 1), end = DateTime(2027, 7, 2);
      final terms = splitYear(start, end, count);
      expect(terms, hasLength(count));
      expect(terms.first.start, start);
      expect(isoDay(terms.last.end), '2027-07-02');
      for (var i = 1; i < count; i++) {
        final next = terms[i - 1].end;
        expect(
          isoDay(terms[i].start),
          isoDay(DateTime(next.year, next.month, next.day + 1)),
        );
      }
    }
  });

  test('les identifiants sont valides et différents', () {
    final ids = {for (var i = 0; i < 50; i++) newSchoolId()};
    expect(ids, hasLength(50));
    expect(
      ids.every(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch,
      ),
      isTrue,
    );
  });

  testWidgets('trois étapes, puis une seule création même après une panne', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final sent = <WizardRow>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SchoolWizardPage(
          today: DateTime(2026, 12, 24),
          countries: const [
            {'code': 'CD', 'name': 'République démocratique du Congo'},
            {'code': 'FR', 'name': 'France'},
          ],
          me: const {'id': 'moi', 'display_name': 'Direction'},
          find: (q) async => [
            {'id': 'nad', 'display_name': 'Nadège', 'username': 'nadege'},
          ],
          create: (params) async {
            sent.add(params);
            if (sent.length == 1) throw Exception('réseau');
          },
        ),
      ),
    );
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tap('Continuer');
    expect(find.text('Écrivez le nom officiel de l’école.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Institut Test');
    await tap('Continuer');
    expect(find.text('Choisissez au moins un niveau.'), findsOneWidget);
    await tap('Primaire');
    await tap('Continuer');

    expect(find.text('2. Le directeur'), findsOneWidget);
    expect(find.text('C’est moi'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nad');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tap('Nadège');
    await tap('Continuer');

    expect(find.text('Année scolaire 2026-2027'), findsOneWidget);
    await tap('6e primaire');
    await tester.enterText(find.byType(TextField).first, '5e primaire B');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tap('Créer l’école');
    expect(find.textContaining('aucun doublon'), findsOneWidget);
    await tap('Créer l’école');
    expect(find.text('Institut Test est créée'), findsOneWidget);

    expect(sent, hasLength(2));
    expect(sent[0]['p_id'], sent[1]['p_id']);
    expect(sent[1]['p_admin'], 'nad');
    expect(sent[1]['p_timezone'], 'Africa/Kinshasa');
    expect(sent[1]['p_starts'], '2026-09-01');
    expect(sent[1]['p_terms'], hasLength(3));
    expect(sent[1]['p_classes'], contains('5e primaire B'));
    expect(sent[1]['p_classes'], isNot(contains('6e primaire')));
    expect(sent[1]['p_classes'], hasLength(6));
  });

  test('le prix écrit normalement devient des centimes', () {
    expect(priceInCents('25'), 2500);
    expect(priceInCents('12,50'), 1250);
    expect(priceInCents('70 000'), 7000000);
    for (final bad in ['', '0', '-5', '1,234', 'dix']) {
      expect(priceInCents(bad), isNull, reason: bad);
    }
  });
}

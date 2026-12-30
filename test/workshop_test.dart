import 'package:colombe/screens/flash_cards_page.dart';
import 'package:colombe/screens/lesson_plan_page.dart';
import 'package:colombe/screens/quiz_pages.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/lesson_plan_pdf.dart';
import 'package:colombe/services/quiz.dart';
import 'package:colombe/services/report_pdf.dart';
import 'package:colombe/services/workshop.dart';
import 'package:colombe/widgets/message_bubble.dart';
import 'package:colombe/widgets/message_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Workshop extends Workshop {
  _Workshop({this.broken = false});
  final bool broken;
  final asked = <Map<String, dynamic>>[];

  @override
  Future<Line> make(String what, Map<String, dynamic> wanted) async {
    if (broken) throw Exception('daily_limit_reached');
    asked.add({...wanted, 'what': what});
    return switch (what) {
      'quiz' => {
        'title': 'Les fractions',
        'questions': [
          {
            'kind': 'one',
            'body': 'La moitié de 10 ?',
            'choices': ['2', '5'],
            'answer': [1],
            'points': 1,
            'why': '5 + 5 = 10',
          },
          {'kind': 'one', 'body': 'Sans réponse', 'choices': <String>[]},
        ],
      },
      'fiche' => {
        'title': 'La fraction',
        'objective': 'Comparer deux fractions',
        'material': 'Craie',
        'homework': 'Exercice 3',
        'steps': [
          {
            'name': 'Révision',
            'minutes': 5,
            'teacher': 'Qu’est-ce qu’une moitié ?',
            'pupils': 'Une part sur deux',
            'board': '1/2',
          },
        ],
      },
      _ => {
        'title': 'Capitales',
        'cards': [
          {'front': 'RDC ?', 'back': 'Kinshasa'},
          {'front': 'Ouganda ?', 'back': 'Kampala'},
        ],
      },
    };
  }

  @override
  Future<String> translate(String text, String to) async => '[$to] $text';
}

class _Quizzes extends Quizzes {
  Line? saved;
  @override
  Future<void> save(Line values) async => saved = values;
}

class _Later extends ScheduledApi {
  final rows = <Line>[];
  @override
  Future<List<Line>> list(String conversation) async => [...rows];
  @override
  Future<void> add(String conversation, String body, DateTime at) async =>
      rows.add({'id': '${rows.length}', 'body': body, 'send_at': '$at'});
  @override
  Future<void> stop(String id) async => rows.removeWhere((r) => r['id'] == id);
}

Future<void> _open(
  WidgetTester tester,
  Widget page, {
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pumpAndSettle();
}

Future<void> _fill(WidgetTester tester, List<String> words) async {
  final fields = find.descendant(
    of: find.byType(Dialog),
    matching: find.byType(TextFormField),
  );
  for (final (i, w) in words.indexed) {
    await tester.enterText(fields.at(i), w);
  }
  await tester.tap(
    find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(FilledButton),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('l’IA propose un quiz, le professeur garde la main', (
    tester,
  ) async {
    final workshop = _Workshop(), quizzes = _Quizzes();
    await _open(
      tester,
      QuizEditorPage(
        quizzes: quizzes,
        workshop: workshop,
        classes: const [
          {
            'id': 'k',
            'name': '6e A',
            'subjects': [
              {'id': 'm', 'name': 'Mathématiques'},
            ],
          },
        ],
      ),
    );
    await tester.tap(find.text('Préparer avec COLOMBE IA'));
    await tester.pumpAndSettle();
    await _fill(tester, ['Les fractions']);
    expect(workshop.asked.single['subject'], 'Mathématiques');
    expect(workshop.asked.single['level'], '6e A');
    // La question sans réponse n'entre pas ; rien n'est envoyé tout seul.
    expect(find.textContaining('La moitié de 10'), findsOne);
    expect(find.textContaining('Sans réponse'), findsNothing);
    expect(quizzes.saved, isNull);
    await tester.ensureVisible(find.text('Envoyer à la classe'));
    await tester.tap(find.text('Envoyer à la classe'));
    await tester.pumpAndSettle();
    expect(quizzes.saved!['p_title'], 'Les fractions');
    expect((quizzes.saved!['p_questions'] as List).single['answer'], [1]);
  });

  testWidgets('une fiche se prépare, se corrige et reste', (tester) async {
    await _open(
      tester,
      LessonPlansPage(user: 'moi', workshop: _Workshop()),
      width: 320,
    );
    await tester.tap(find.text('Nouvelle fiche'));
    await tester.pumpAndSettle();
    await _fill(tester, ['Maths', 'Fractions', '6e']);
    expect(find.text('Comparer deux fractions'), findsOne);
    await tester.tap(find.textContaining('1. Révision'));
    await tester.pumpAndSettle();
    await _fill(tester, ['10', 'Montrez une moitié']);
    expect(find.text('Montrez une moitié'), findsOne);
    final kept = await const WorkshopShelf('fiches').all('moi');
    expect((kept.single['steps'] as List).single['minutes'], '10');
    expect(
      (await lessonPlanPdf(('École', kept.single))).length,
      greaterThan(900),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('les cartes : une carte ratée revient', (tester) async {
    await _open(tester, FlashCardsPage(user: 'moi', workshop: _Workshop()));
    await tester.tap(find.text('Nouvelles cartes'));
    await tester.pumpAndSettle();
    await _fill(tester, ['Géo', 'Capitales', '6e']);
    expect(find.text('Kinshasa'), findsNothing);
    await tester.tap(find.text('RDC ?'));
    await tester.pumpAndSettle();
    expect(find.text('Kinshasa'), findsOne);
    await tester.tap(find.text('À revoir'));
    await tester.pumpAndSettle();
    for (final front in ['Ouganda ?', 'RDC ?']) {
      await tester.tap(find.text(front));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Je savais'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Tu sais toutes les cartes'), findsOne);
  });

  testWidgets('la limite du jour se dit clairement', (tester) async {
    await _open(
      tester,
      FlashCardsPage(user: 'moi', workshop: _Workshop(broken: true)),
    );
    await tester.tap(find.text('Nouvelles cartes'));
    await tester.pumpAndSettle();
    await _fill(tester, ['Géo', 'Capitales', '6e']);
    expect(find.textContaining('finies pour aujourd’hui'), findsOne);
  });

  testWidgets('traduire demande l’accord une seule fois', (tester) async {
    await _open(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showTranslation(context, 'Habari', workshop: _Workshop()),
            child: const Text('Essai'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Essai'));
    await tester.pumpAndSettle();
    expect(find.textContaining('service extérieur'), findsOne);
    await tester.tap(find.text('Traduire'));
    await tester.pumpAndSettle();
    expect(find.text('[fr] Habari'), findsOne);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Essai'));
    await tester.pumpAndSettle();
    expect(find.textContaining('service extérieur'), findsNothing);
    expect(
      actionsFor(
        message: {'id': 'x', 'body': 'a', 'created_at': '2026-12-30T01:00:00Z'},
        mine: false,
        now: DateTime.utc(2026, 12, 30, 2),
      ),
      contains(MessageAction.translate),
    );
  });

  testWidgets('programmer un message, puis le retirer', (tester) async {
    final api = _Later();
    var added = false;
    await _open(
      tester,
      ScheduledPage(
        conversation: 'c',
        text: 'Bonne année',
        api: api,
        onAdded: () => added = true,
      ),
    );
    await _fill(tester, ['Bonne année à tous']);
    expect(added, true);
    expect(find.text('Bonne année à tous'), findsOne);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Rien de programmé'), findsOne);
  });

  test('le bulletin porte son code de contrôle', () async {
    ReportSheet sheet(String? seal) => ReportSheet(
      school: 'Institut',
      student: 'Amani',
      summary: 'Place : 1 / 3',
      validated: '20/12/2026',
      national: 'RDC 123',
      seal: seal,
    );
    final plain = await reportPdf(sheet(null));
    final sealed = await reportPdf(sheet('0123456789ABCDEF01234567'));
    expect(sealed.length, greaterThan(plain.length));
    expect(
      shownSeal('0123456789ABCDEF01234567'),
      '0123 4567 89AB CDEF 0123 4567',
    );
  });
}

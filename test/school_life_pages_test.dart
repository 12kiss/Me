import 'package:colombe/screens/news_page.dart';
import 'package:colombe/screens/school_chat_page.dart';
import 'package:colombe/screens/work_pages.dart';
import 'package:colombe/services/campus.dart';
import 'package:colombe/services/school_work.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Chat extends ClassChat {
  _Chat({this.moderate = false}) : super('e', 'k');
  final bool moderate;
  final sent = <String>[];
  @override
  String get me => 'moi';
  @override
  Stream<List<ChatRow>> messages() => Stream.value([
    {
      'id': '3',
      'sender_id': 'moi',
      'body': 'Merci',
      'created_at': '2026-12-29T08:02:00Z',
    },
    {
      'id': '2',
      'sender_id': 'p',
      'body': 'Interro demain',
      'created_at': '2026-12-29T08:01:00Z',
    },
    {
      'id': '1',
      'sender_id': 'a',
      'body': 'Message supprimé',
      'deleted_at': '2026-12-29T08:00:30Z',
      'created_at': '2026-12-29T08:00:00Z',
    },
  ]);
  @override
  Future<ChatRow> people() async => {
    'moderate': moderate,
    'people': [
      {'id': 'moi', 'name': 'Moi', 'role': 'student'},
      {'id': 'p', 'name': 'Prof Exemple', 'role': 'teacher'},
      {'id': 'a', 'name': 'Amina', 'role': 'student'},
    ],
  };
  @override
  Future<void> send(String body) async => sent.add(body);
  @override
  Future<void> remove(String id) async => sent.add('retirer $id');
}

class _Campus extends Campus {
  const _Campus() : super('e');
  @override
  Future<List<Line>> published() async => [
    {
      'id': 'i1',
      'kind': 'announcement',
      'title': 'Rentrée le 5 janvier',
      'created_at': '2026-12-28T08:00:00Z',
    },
    {
      'id': 'i2',
      'kind': 'resource',
      'title': 'Formulaire de maths',
      'class_id': 'k',
      'subject_id': 's',
      'created_at': '2026-12-27T08:00:00Z',
    },
    {
      'id': 'i3',
      'kind': 'lesson',
      'title': 'Leçon d’une autre classe',
      'class_id': 'autre',
      'created_at': '2026-12-26T08:00:00Z',
    },
  ];
  @override
  Future<List<Line>> rows(String table) async => table == 'school_classes'
      ? [
          {'id': 'k', 'name': '7e'},
        ]
      : [
          {'id': 's', 'name': 'Maths'},
        ];
}

class _Work extends SchoolWork {
  const _Work() : super('e');
  @override
  Future<List<Line>> events() async => [
    {
      'id': 'e1',
      'title': 'Réunion des parents',
      'description': '',
      'starts_at': '2027-01-08T08:00:00Z',
      'ends_at': '2027-01-08T10:00:00Z',
    },
  ];
  @override
  Future<List<Line>> contacts(String student) async => [
    {
      'id': 'p',
      'name': 'Prof Exemple',
      'role': 'teacher',
      'head': true,
      'subjects': 'Maths, Physique',
    },
    {
      'id': 'd',
      'name': 'Direction Exemple',
      'role': 'admin',
      'head': false,
      'subjects': null,
    },
  ];
}

Future<void> _open(WidgetTester tester, Widget page, [double width = 360]) {
  tester.view.physicalSize = Size(width, 850);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester
      .pumpWidget(MaterialApp(key: UniqueKey(), home: page))
      .then((_) => tester.pumpAndSettle());
}

void main() {
  testWidgets('le groupe de classe montre qui parle', (tester) async {
    final chat = _Chat();
    await _open(
      tester,
      SchoolChatPage(school: 'e', classId: 'k', title: '7e', chat: chat),
    );
    expect(find.text('Prof Exemple · Enseignant'), findsOneWidget);
    expect(find.text('Amina'), findsOneWidget);
    expect(find.text('Message supprimé'), findsOneWidget);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Bonjour');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(chat.sent, ['Bonjour']);
    // Un élève ne retire pas le message d'un autre.
    await tester.longPress(find.text('Interro demain'));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer ce message ?'), findsNothing);
    await tester.longPress(find.text('Merci'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    expect(chat.sent.last, 'retirer 3');
    // Le professeur, oui.
    final teacher = _Chat(moderate: true);
    await _open(
      tester,
      SchoolChatPage(school: 'e', classId: 'k', title: '7e', chat: teacher),
    );
    await tester.longPress(find.text('Interro demain'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    expect(teacher.sent, ['retirer 2']);
  });

  testWidgets('une copie part seulement si elle contient quelque chose', (
    tester,
  ) async {
    final sent = <Object>[];
    var refuse = true;
    await _open(
      tester,
      SubmitPage(
        item: const {'title': 'Exercice 3', 'body': 'Page 12'},
        before: const {
          'answer': '',
          'files': ['e/d/moi/1000000001_page_1.jpg'],
        },
        send: (answer, kept, added) async {
          if (refuse) throw Exception('attempts_reached');
          sent.addAll([answer, kept, added.length]);
        },
      ),
      320,
    );
    expect(find.text('page_1.jpg'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Rendre de nouveau'));
    await tester.tap(find.text('Rendre de nouveau'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.enterText(find.byType(TextField), 'Voici ma réponse');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Rendre de nouveau'));
    await tester.tap(find.text('Rendre de nouveau'));
    await tester.pumpAndSettle();
    expect(find.textContaining('déjà utilisées'), findsOneWidget);
    expect(find.text('Voici ma réponse'), findsOneWidget);
    refuse = false;
    await tester.tap(find.text('Rendre de nouveau'));
    await tester.pumpAndSettle();
    expect(sent, ['Voici ma réponse', <String>[], 0]);
  });

  testWidgets('le professeur lit la copie avant de noter', (tester) async {
    num? given;
    await _open(
      tester,
      CopyPage(
        item: const {'title': 'Exercice 3', 'max_points': 10},
        copy: const {'answer': 'x = 4', 'files': <String>[]},
        name: 'Amina',
        grade: (score, feedback) async => given = score,
      ),
    );
    expect(find.text('x = 4'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '12');
    await tester.tap(find.text('Enregistrer la note'));
    await tester.pumpAndSettle();
    expect(given, isNull);
    await tester.enterText(find.byType(TextField).first, '7,5');
    await tester.tap(find.text('Enregistrer la note'));
    await tester.pumpAndSettle();
    expect(given, 7.5);
  });

  testWidgets('le fil garde annonces, documents et dates', (tester) async {
    final opened = <Object?>[];
    await _open(
      tester,
      NewsPage(
        campus: const _Campus(),
        work: const _Work(),
        classes: const {'k'},
        onItem: (i) async => opened.add(i['id']),
      ),
      320,
    );
    await tester.tap(find.text('Rentrée le 5 janvier'));
    await tester.pumpAndSettle();
    expect(opened, ['i1']);
    await tester.tap(find.text('Leçons et documents 1'));
    await tester.pumpAndSettle();
    expect(find.text('Formulaire de maths'), findsOneWidget);
    expect(find.text('Leçon d’une autre classe'), findsNothing);
    await tester.tap(find.text('Agenda 1'));
    await tester.pumpAndSettle();
    expect(find.text('Réunion des parents'), findsOneWidget);
    expect(find.text('Ajouter une date'), findsNothing);
  });

  testWidgets('le parent écrit au bon professeur', (tester) async {
    String? to;
    await _open(
      tester,
      SchoolContactsPage(
        work: const _Work(),
        student: 'x',
        roles: const {'admin': 'Direction'},
        onWrite: (user, _) => to = user,
      ),
    );
    expect(find.text('Titulaire · Maths, Physique'), findsOneWidget);
    await tester.tap(find.text('Prof Exemple'));
    expect(to, 'p');
  });
}

import 'package:colombe/screens/notices_page.dart';
import 'package:colombe/services/notice_service.dart';
import 'package:colombe/widgets/fee_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Map<String, dynamic> feed({String at = '1', int count = 1}) => {
    'chats': [
      {
        'key': 'chat:c1',
        'group': true,
        'conversation': 'c1',
        'title': 'Profs',
        'body': 'Maître : Bonjour',
        'sender': 's',
        'count': count,
        'last_at': at,
      },
      {
        'key': 'class:k1',
        'group': true,
        'conversation': 'k1',
        'school': 'e1',
        'title': '6e A',
        'body': 'Classe !',
        'count': 1,
        'last_at': '1',
      },
    ],
    'notices': [
      {
        'id': 7,
        'kind': 'homework',
        'title': 'Nouveau devoir',
        'body': 'Maths',
        'target': {'page': 'school', 'school': 'e1'},
      },
    ],
  };

  test(
    'une notification s’affiche une fois, puis seulement s’il y a du nouveau',
    () {
      final shown = <String, String>{};
      final first = noticesToShow(feed(), shown);
      expect(first.map((n) => n.title), ['Profs', '6e A', 'Nouveau devoir']);
      expect(first[1].target['page'], 'class');
      expect(first[1].target['school'], 'e1');
      expect(noticesToShow(feed(), shown), isEmpty);
      final next = noticesToShow(feed(at: '2', count: 3), shown);
      expect(next.single.title, 'Profs · 3 messages');
      expect(next.single.id, first.first.id);
    },
  );

  test('la discussion ouverte ne sonne pas', () {
    final shown = <String, String>{};
    final list = noticesToShow(feed(), shown, openChat: 'chat:c1');
    expect(list.map((n) => n.key), isNot(contains('chat:c1')));
    expect(noticesToShow(feed(), shown), isEmpty);
  });

  test('seuls les appels encore valables sonnent', () {
    final calls = callsOf({
      'calls': [
        {'id': 'aaaaaaaa', 'title': 'Paul', 'group': false, 'left': 42},
        {'id': 'bbbbbbbb', 'title': 'Trop tard', 'group': false, 'left': 0},
      ],
    });
    expect(calls.single.title, 'Paul');
    expect(calls.single.left, const Duration(seconds: 42));
    expect(callsOf(const {}), isEmpty);
  });

  test('les numéros sont stables, positifs et différents', () {
    expect(noticeId('chat:c1'), noticeId('chat:c1'));
    final ids = {for (var i = 0; i < 2000; i++) noticeId('notice:$i')};
    expect(ids.length, greaterThan(1995));
    expect(ids.every((id) => id >= 0 && id <= 0x7fffffff), isTrue);
  });

  test('seuls les rappels à venir sont programmés', () {
    final now = DateTime.utc(2026, 12, 24, 12);
    final list = remindersOf({
      'reminders': [
        {
          'key': 'a',
          'kind': 'courses',
          'title': 'Cours',
          'body': '',
          'at': '2026-12-24T11:00:00Z',
        },
        {
          'key': 'b',
          'kind': 'fees',
          'title': 'Frais',
          'body': '',
          'at': '2026-12-25T06:00:00Z',
        },
        {
          'key': 'c',
          'kind': 'fees',
          'title': 'Illisible',
          'body': '',
          'at': 'demain',
        },
      ],
    }, now);
    expect(list.single.title, 'Frais');
  });

  test(
    'les frais tiennent compte des paiements, des annulations et des classes',
    () {
      final states = feesOf(
        'a',
        now: DateTime(2026, 12, 24),
        enrollments: const [
          {'user_id': 'a', 'class_id': 'k1'},
        ],
        fees: const [
          {
            'id': 'f1',
            'title': 'Minerval',
            'amount': '50.00',
            'currency': 'USD',
            'due_on': '2026-12-20',
          },
          {
            'id': 'f2',
            'title': 'Uniforme',
            'amount': 20,
            'currency': 'USD',
            'due_on': '2027-01-10',
            'class_id': 'k1',
          },
          {
            'id': 'f3',
            'title': 'Autre classe',
            'amount': 20,
            'currency': 'USD',
            'due_on': '2027-01-10',
            'class_id': 'k2',
          },
          {
            'id': 'f4',
            'title': 'Annulé',
            'amount': 20,
            'currency': 'USD',
            'due_on': '2027-01-10',
            'cancelled_at': 'x',
          },
        ],
        payments: const [
          {'fee_id': 'f1', 'student_id': 'a', 'amount': 20.5},
          {
            'fee_id': 'f1',
            'student_id': 'a',
            'amount': 10,
            'cancelled_at': 'x',
          },
          {'fee_id': 'f1', 'student_id': 'b', 'amount': 50},
          {'fee_id': 'f2', 'student_id': 'a', 'amount': 20},
        ],
      );
      expect(states.map((s) => s.fee['id']), ['f1', 'f2']);
      expect(states.first.left, 29.5);
      expect(states.first.late, isTrue);
      expect(states.last.left, 0);
      expect(money(states.first.left, 'USD'), '29,50 USD');
      expect(money(50, 'USD'), '50 USD');
    },
  );

  testWidgets('le centre ouvre la bonne page et marque comme lu', (
    tester,
  ) async {
    final read = <List<int>?>[];
    Map<String, dynamic>? target;
    await tester.pumpWidget(
      MaterialApp(
        home: NoticesPage(
          load: () async => [
            {
              'id': 7,
              'kind': 'fees',
              'title': 'Nouveau frais scolaire · Amina',
              'body': 'Minerval',
              'target': {'page': 'school', 'school': 'e1'},
              'created_at': '2026-12-24T10:00:00Z',
              'read_at': null,
            },
          ],
          markRead: ([ids]) async => read.add(ids),
          open: (_, value) async => target = value,
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('Tout marquer comme lu'), findsOneWidget);
    await tester.tap(find.text('Nouveau frais scolaire · Amina'));
    await tester.pump();
    expect(read, [
      [7],
    ]);
    expect(target?['school'], 'e1');
    expect(find.byTooltip('Tout marquer comme lu'), findsNothing);
  });
}

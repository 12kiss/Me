import 'package:colombe/screens/community_pages.dart';
import 'package:colombe/services/community_service.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/ui.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row({String role = 'owner'}) => {
  'id': 'c',
  'name': 'Quartier Mudzi Pela',
  'about': 'Entraide entre voisins.',
  'rules': 'Respect.',
  'emoji': '🌿',
  'color': 2,
  'approval': true,
  'announce': 'a',
  'role': role,
  'members': 148,
  'code': role == 'member' ? null : 'K7MPX2RQ9T',
  'requests': role == 'member' ? 0 : 3,
  'groups': [
    {
      'id': 'g1',
      'title': 'Sécurité',
      'open': true,
      'joined': false,
      'members': 3,
    },
    {
      'id': 'g2',
      'title': 'Comité',
      'open': false,
      'joined': false,
      'members': 2,
    },
  ],
  'events': [
    {
      'id': 'e',
      'title': 'Salongo du samedi',
      'place': 'Rond-point',
      'starts_at': '2027-01-02T07:00:00Z',
      'yes': 4,
      'maybe': 0,
      'mine': null,
    },
  ],
};

class _Fake extends CommunityService {
  _Fake(this.role, {this.pupil = false});
  final String role;
  final bool pupil;
  final done = <String>[];

  @override
  Future<List<Community>> load() async =>
      CommunityService.mine.value = [Community.fromMap(_row(role: role))];
  @override
  Future<void> going(String event, String answer) async =>
      done.add('$event $answer');
  @override
  Future<CommunityLook?> look(String code) async => code.contains('RIEN')
      ? null
      : (
          community: Community.fromMap(_row(role: 'member')),
          joined: false,
          allowed: !pupil,
          waiting: false,
        );
  @override
  Future<String> join(String code) async => 'waiting';
}

Future<void> _show(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(320, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(() => CommunityService.mine.value = const []);
  await tester.pumpWidget(MaterialApp(theme: colombeTheme(), home: page));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('un membre répond à un événement et ne voit aucun réglage', (
    tester,
  ) async {
    final service = _Fake('member');
    await _show(tester, CommunityPage(id: 'c', service: service));
    expect(find.text('148 membres'), findsOneWidget);
    expect(find.text('Seuls les responsables publient'), findsOneWidget);
    expect(find.text('Personnes'), findsNothing);
    expect(find.text('Ajouter'), findsNothing);
    expect(find.byTooltip('Inviter'), findsNothing);
    expect(find.text('Entrer'), findsOneWidget);
    await tester.tap(find.text('Je viens (4)'));
    await tester.pumpAndSettle();
    expect(service.done, ['e yes']);
    await tester.tap(find.text('Comité'));
    await tester.pump();
    expect(find.textContaining('Groupe fermé'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('le propriétaire voit le code et les demandes', (tester) async {
    await _show(tester, CommunityPage(id: 'c', service: _Fake('owner')));
    expect(find.text('3 demandes à traiter'), findsOneWidget);
    await tester.tap(find.byTooltip('Inviter'));
    await tester.pumpAndSettle();
    expect(find.text('K7MPX-2RQ9T'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('entrer avec un code montre d’abord la communauté', (
    tester,
  ) async {
    await _show(tester, CommunityJoinPage(service: _Fake('member')));
    await tester.enterText(find.byType(TextField), 'RIEN-RIENRIEN');
    await tester.pump();
    await tester.tap(find.text('Voir la communauté'));
    await tester.pumpAndSettle();
    expect(find.textContaining('aucune communauté'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'K7MPX-2RQ9T');
    await tester.pump();
    await tester.tap(find.text('Voir la communauté'));
    await tester.pumpAndSettle();
    expect(find.text('Respect.'), findsOneWidget);
    await tester.tap(find.text('Demander à entrer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Demande envoyée'), findsOneWidget);
  });

  testWidgets('un élève d’ailleurs ne peut pas entrer', (tester) async {
    await _show(
      tester,
      CommunityJoinPage(service: _Fake('member', pupil: true)),
    );
    await tester.enterText(find.byType(TextField), 'K7MPX-2RQ9T');
    await tester.pump();
    await tester.tap(find.text('Voir la communauté'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Un élève entre seulement'), findsOneWidget);
    expect(find.text('Demander à entrer'), findsNothing);
  });
}

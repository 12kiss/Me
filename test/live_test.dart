import 'package:colombe/screens/live_page.dart';
import 'package:colombe/screens/plan_payment_page.dart';
import 'package:colombe/services/plan_payment.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/widgets/ai_links.dart';
import 'package:colombe/widgets/colombe_gif.dart';
import 'package:colombe/widgets/emoji_tray.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Pay extends PlanPayments {
  _Pay(this.states, {this.ready = true});
  final List<String> states;
  final bool ready;
  String? number, way;

  @override
  Future<bool> open() async => ready;
  @override
  Future<List<Map<String, dynamic>>> plans() async => [
    {
      'id': 'p',
      'name': 'École complète',
      'amount_minor': 2500,
      'currency': 'USD',
      'period_days': 30,
    },
  ];
  @override
  Future<Map<String, dynamic>?> subscription(String school) async => null;
  @override
  Future<({String id, String? url})> start(
    String school,
    String plan,
    PayWay way,
    String? number,
  ) async {
    this.way = way.id;
    this.number = number;
    return (id: 'x', url: null);
  }

  @override
  Future<String> check(String id) async => states.removeAt(0);
}

void main() {
  Future<void> show(WidgetTester tester, Widget page, {double width = 390}) {
    tester.view.physicalSize = Size(width, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(MaterialApp(theme: colombeTheme(), home: page));
  }

  test('un numéro va avec le bon moyen de paiement', () {
    final [mpesa, airtel, orange, card] = PlanPayments.ways;
    for (final text in [
      '0812345678',
      '+243 81 234 56 78',
      '00243812345678',
      '812345678',
    ]) {
      expect(PlanPayments.phone(text, mpesa), '243812345678');
      expect(PlanPayments.phone(text, airtel), isNull);
    }
    expect(PlanPayments.phone('0991234567', airtel), '243991234567');
    expect(PlanPayments.phone('0851234567', orange), '243851234567');
    expect(PlanPayments.phone('0812', mpesa), isNull);
    expect(PlanPayments.phone('0812345678', card), isNull);
  });

  testWidgets('payer le tarif, attendre, puis voir que c’est reçu', (
    tester,
  ) async {
    final pay = _Pay(['pending', 'confirmed']);
    await show(
      tester,
      PlanPaymentPage(
        school: 'e',
        name: 'Institut Exemple',
        service: pay,
        pause: const Duration(seconds: 1),
      ),
      width: 320,
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('École complète'), findsOneWidget);
    await tester.tap(find.text('Payer'));
    await tester.pump();
    expect(pay.way, isNull);
    await tester.enterText(find.byType(TextField), '0812345678');
    await tester.tap(find.text('Payer'));
    await tester.pump();
    expect((pay.way, pay.number), ('mpesa', '243812345678'));
    expect(find.text('Confirme le paiement'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(find.text('Paiement reçu'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sans compte marchand, rien ne peut être payé', (tester) async {
    await show(
      tester,
      PlanPaymentPage(
        school: 'e',
        name: 'Institut',
        service: _Pay([], ready: false),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Payer'), findsNothing);
    expect(find.textContaining('pas encore ouvert'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('le tableau en direct montre les vrais totaux', (tester) async {
    await show(
      tester,
      LivePage(
        read: () async => {
          'accounts': 1250000,
          'online': 12,
          'today': 340,
          'pupils': 900,
          'students': 80,
          'teachers': 45,
          'parents': 60,
          'schools': 7,
          'countries': 2,
          'by_country': [
            {'code': 'CD', 'name': 'RD Congo', 'n': 1200},
            {'code': 'RW', 'name': 'Rwanda', 'n': 50},
          ],
          'growth': [
            for (var i = 0; i < 30; i++) {'d': '2026-12-01', 'n': i},
          ],
        },
      ),
      width: 320,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1\u202F250\u202F000'), findsOneWidget);
    expect(find.text('Professeurs'), findsOneWidget);
    expect(find.text('🇨🇩'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('le tableau partagé se lit au milieu des phrases', () {
    final parts = boardsIn(
      'Regarde :\n| Étape | Calcul |\n|---|---|\n| Aire | 12 × 5 |\n| Volume | ? |\nÀ toi !',
    );
    expect(parts.map((p) => p.board != null), [false, true, false]);
    expect(parts[1].board, [
      ['Étape', 'Calcul'],
      ['Aire', '12 × 5'],
      ['Volume', '?'],
    ]);
    expect(boardsIn('|x| vaut 3').single.board, isNull);
  });

  testWidgets('les GIF : ceux de COLOMBE et ceux du monde', (tester) async {
    SharedPreferences.setMockInitialValues({});
    for (final gif in [...ColombeGif.all, ...ColombeGif.stickers]) {
      expect(ColombeGif.find(gif.code), gif);
      expect(gif.code, matches(RegExp(r'^colombe:[a-z]{2,24}$')));
    }
    expect(WorldGif.codeOf('❤️‍🔥'), 'monde:2764_fe0f_200d_1f525');
    expect(WorldGif.emojiOf('monde:2764_fe0f_200d_1f525'), '❤️‍🔥');
    expect(WorldGif.valid('monde:../x'), isFalse);
    await tester.runAsync(() async {
      for (final emoji in await WorldGif.load()) {
        expect(WorldGif.valid(WorldGif.codeOf(emoji)), isTrue);
      }
    });
    final sent = <String>[];
    await show(
      tester,
      Scaffold(
        body: EmojiTray(
          onPick: (_) {},
          onGif: (code, label) => sent.add('$code $label'),
        ),
      ),
      width: 320,
    );
    for (
      var i = 0;
      i < 20 && find.text('GIF COLOMBE').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await tester.tap(find.text('GIF COLOMBE'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Bonjour !'));
    expect(sent, ['colombe:bonjour Bonjour !']);
    await tester.tap(find.text('GIF du monde'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.play_circle_fill_rounded).first);
    expect(sent.last, startsWith('monde:'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

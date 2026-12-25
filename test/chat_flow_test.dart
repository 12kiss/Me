import 'package:colombe/screens/forward_page.dart';
import 'package:colombe/services/chat_prefs.dart';
import 'package:colombe/widgets/chat_motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ChatPrefs.reset();
  });

  test('le rangement est gardé sur l’appareil, séparé par compte', () async {
    final prefs = ChatPrefs.of('david');
    await prefs.setDraft('c', 'à finir');
    await prefs.togglePin('c');
    await prefs.setUnread('c', true);
    await prefs.setGone('c', 'm1', true);
    ChatPrefs.reset();
    final again = ChatPrefs.of('david');
    await again.ready;
    expect(again.draft('c'), 'à finir');
    expect(again.isPinned('c'), isTrue);
    expect(again.isUnread('c'), isTrue);
    expect(again.isGone('c', 'm1'), isTrue);
    await again.setGone('c', 'm1', false);
    expect(again.isGone('c', 'm1'), isFalse);
    final other = ChatPrefs.of('amina');
    await other.ready;
    expect(other.draft('c'), isEmpty);
  });

  test('une discussion retirée revient avec un message plus récent', () async {
    final prefs = ChatPrefs.of('david');
    final last = DateTime.utc(2026, 12, 26, 1);
    await prefs.hide('c', last);
    expect(prefs.isHidden('c', last), isTrue);
    expect(prefs.isHidden('c', last.add(const Duration(seconds: 1))), isFalse);
  });

  testWidgets('glisser loin répond, glisser un peu ne fait rien', (t) async {
    var replies = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SwipeToReply(
            onReply: () => replies++,
            child: const SizedBox(width: 300, height: 60, child: Text('Salut')),
          ),
        ),
      ),
    );
    await t.drag(find.text('Salut'), const Offset(35, 0));
    await t.pumpAndSettle();
    expect(replies, 0);
    await t.drag(find.text('Salut'), const Offset(140, 0));
    await t.pumpAndSettle();
    expect(replies, 1);
  });

  testWidgets('transférer propose les autres discussions', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: ForwardPage(
          except: 'a',
          load: () async => const [
            (id: 'a', title: 'Amina', group: false, person: 'x'),
            (id: 'n', title: 'Nadia', group: false, person: 'y'),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Nadia'), findsOneWidget);
    expect(find.text('Amina'), findsNothing);
  });
}

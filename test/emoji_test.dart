import 'package:colombe/services/emojis.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/widgets/emoji_tray.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('chercher, choisir une peau, retrouver ses récents', (
    tester,
  ) async {
    await tester.runAsync(EmojiBook.load);
    final all = [for (final g in EmojiBook.ready!) ...g.emojis];
    expect(all.length, greaterThan(1800));
    expect(all.every((e) => onlyEmojis(e.char)), isTrue);
    expect(EmojiBook.find('congo').map((e) => e.char), contains('🇨🇩'));
    expect(EmojiBook.find('fete').map((e) => e.char), contains('🎉'));
    expect(EmojiBook.find('zzzz'), isEmpty);

    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final picked = <String>[];
    var erased = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: colombeTheme(),
        home: Scaffold(
          body: EmojiTray(onPick: picked.add, onErase: () => erased++),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Drapeaux'));
    await tester.pump();
    expect(find.text('Drapeaux'), findsOneWidget);
    await tester.tap(find.byTooltip('Effacer'));
    expect(erased, 1);
    await tester.tap(find.byTooltip('Chercher un emoji'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'pouce vers le haut');
    await tester.pump();
    await tester.longPress(find.text('👍').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Foncée'));
    await tester.pumpAndSettle();
    expect(picked, ['👍🏾']);
    expect(EmojiBook.recent.first, '👍🏾');
    expect(tester.takeException(), isNull);
  });

  test('un texte n’est jamais pris pour un emoji', () {
    expect(onlyEmojis('👍🏾 🇨🇩'), isTrue);
    expect(onlyEmojis('1️⃣'), isTrue);
    for (final text in ['', ' ', '1', 'ok 👍', 'نعم', '#']) {
      expect(onlyEmojis(text), isFalse, reason: text);
    }
  });
}

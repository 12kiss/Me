import 'package:colombe/services/emojis.dart';
import 'package:colombe/services/finger_service.dart';
import 'package:colombe/services/lock_service.dart';
import 'package:colombe/services/place_reader.dart';
import 'package:colombe/widgets/colombe_gif.dart';
import 'package:colombe/widgets/emoji_tray.dart';
import 'package:colombe/widgets/lock_gate.dart';
import 'package:colombe/widgets/message_bubble.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('colombe/appareil');
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void phone(WidgetTester tester, Object? Function(MethodCall call) answer) {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => answer(call),
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
  }

  test('la position devient une carte, un faux lien reste du texte', () {
    const here = Place(1.56789, -30.25);
    final back = Place.of(here.message)!;
    expect((back.lat, back.lng), (1.56789, -30.25));
    for (final fake in [
      here.message.replaceFirst('www.openstreetmap.org', 'piege.example'),
      '${here.message}\nAutre texte',
      here.message.replaceAll('1.56789', '99.5'),
      '📍 Ma position',
    ]) {
      expect(Place.of(fake), isNull, reason: fake);
    }
  });

  testWidgets('un sticker sans bulle, une position à toucher', (tester) async {
    final sticker = {
      'id': 's',
      'body': 'GIF J’ai compris',
      'created_at': '2026-12-30T01:00:00Z',
      'media': {'kind': 'gif', 'code': 'colombe:scompris'},
    };
    expect(isSticker(sticker), true);
    expect(
      isSticker({
        ...sticker,
        'media': {'kind': 'gif', 'code': 'colombe:merci'},
      }),
      false,
    );
    for (final gif in ColombeGif.stickers) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Center(child: ColombeGifView(gif))),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text(gif.label), findsOne);
    }
    await tester.runAsync(EmojiBook.load);
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EmojiTray(
            height: 500,
            onPick: (_) {},
            onGif: (code, _) => sent.add(code),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Stickers'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(ColombeGifView).first);
    expect(sent, ['colombe:sbravo']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('l’empreinte ouvre, le code marche toujours', (tester) async {
    await tester.runAsync(() => LockService.set('moi', '123456'));
    var good = false, asked = 0, opened = 0;
    phone(
      tester,
      (call) => call.method == 'finger'
          ? true
          : () {
              asked++;
              return good;
            }(),
    );
    Widget screen() => MaterialApp(
      home: LockScreen(key: UniqueKey(), user: 'moi', onOpen: () => opened++),
    );
    // Pas choisie : le téléphone ne demande rien.
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect((asked, opened), (0, 0));
    await FingerService.set('moi', true);
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect((asked, opened), (1, 0));
    good = true;
    await tester.tap(find.text('Ouvrir avec l’empreinte'));
    await tester.pumpAndSettle();
    expect((asked, opened), (2, 1));
    // Après cinq mauvais codes, l'empreinte ne sauve pas.
    SharedPreferences.setMockInitialValues({
      'colombe_lock_moi': 'a|b',
      'colombe_lock_miss_moi': LockService.attempts,
      'colombe_finger_moi': true,
    });
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect((asked, opened), (2, 1));
    await LockService.clear('moi');
    expect(await FingerService.enabled('moi'), false);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('la position : accord, refus, localisation coupée', (
    tester,
  ) async {
    Object? answer = {'lat': 1.5, 'lng': 30.2};
    phone(tester, (_) {
      final now = answer;
      if (now is PlatformException) throw now;
      return answer;
    });
    expect(Place.available, true);
    expect((await Place.read())!.lat, 1.5);
    answer = null;
    expect(await Place.read(), isNull);
    answer = PlatformException(code: 'off');
    await expectLater(Place.read(), throwsA(isA<PlatformException>()));
    debugDefaultTargetPlatformOverride = null;
  });
}

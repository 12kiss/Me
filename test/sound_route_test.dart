import 'package:colombe/services/sound_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Chrome sur Android : les enceintes, sauf avec un casque', () {
    const speaker = (id: 's', label: 'Speakerphone');
    const ear = (id: 'e', label: 'Headset earpiece');
    expect(SoundRoute.loudMicrophone([ear, speaker]), 's');
    expect(
      SoundRoute.loudMicrophone([
        speaker,
        (id: 'w', label: 'Wired headset'),
        ear,
      ]),
      isNull,
    );
    expect(SoundRoute.loudMicrophone([(id: 'x', label: '')]), isNull);
  });

  test('Android : on redemande tant que le téléphone n’a pas obéi', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var asked = 0;
    const channel = MethodChannel('colombe/appareil');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'loud');
      return ++asked == 2;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await SoundRoute.loud(lift: true), isTrue);
    expect(asked, 2);
  });
}

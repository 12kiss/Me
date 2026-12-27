import 'package:colombe/services/device_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('un nom de fichier reste valable partout', () {
    expect(
      DeviceFiles.cleanName('Leçon 1/2 : "eau"?.pdf'),
      'Leçon 1 2 eau .pdf',
    );
    expect(DeviceFiles.cleanName('../../x.txt'), 'x.txt');
    expect(DeviceFiles.cleanName('  '), 'COLOMBE');
    expect(DeviceFiles.cleanName('${'a' * 200}.pdf').length, 90);
    expect(DeviceFiles.cleanName('${'a' * 200}.pdf'), endsWith('.pdf'));
  });

  test(
    'un fichier est rangé une seule fois, et jamais si c’est coupé',
    () async {
      SharedPreferences.setMockInitialValues({});
      final calls = <String>[];
      var refuse = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('colombe/files'), (
            call,
          ) async {
            calls.add('${(call.arguments as Map)['mime']}');
            return refuse ? null : 'Galerie, COLOMBE';
          });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final bytes = Uint8List(3);
      final name = DeviceFiles.mediaName('0000-1111-2222-3333', 'jpg');
      expect(await DeviceFiles.keep('a', name, bytes), isFalse);
      refuse = false;
      expect(await DeviceFiles.keep('a', name, bytes), isTrue);
      expect(await DeviceFiles.keep('a', name, bytes), isTrue);
      expect(calls, ['image/jpeg', 'image/jpeg']);
      await DeviceFiles.setAuto(false);
      expect(await DeviceFiles.keep('b', name, bytes), isFalse);
      expect(calls.length, 2);
      debugDefaultTargetPlatformOverride = null;
    },
  );
}

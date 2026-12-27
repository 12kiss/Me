// Essai sur un Android vide : la mise à jour doit s'installer sans aucun toucher.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final build = (await PackageInfo.fromPlatform()).buildNumber;
  runApp(
    MaterialApp(
      home: Scaffold(body: Center(child: Text('Essai $build'))),
    ),
  );
  const channel = MethodChannel('colombe/miseajour');
  final free = await channel.invokeMethod<bool>('free');
  final alone = await channel.invokeMethod<bool>('later', {
    'path': '/sdcard/Android/data/com.colombe.colombe/files/suite.apk',
  });
  // ignore: avoid_print
  print('MAJ fabrication $build, réseau gratuit $free, seule $alone');
}

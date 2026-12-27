// Essai sur un Android vide : la mise à jour doit s'installer sans aucun toucher.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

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
  // Rangée au même endroit que la vraie mise à jour.
  final path = '${(await getTemporaryDirectory()).path}/COLOMBE-essai.apk';
  final next = File('/data/local/tmp/suite.apk');
  if (next.existsSync()) await next.copy(path);
  final alone = await channel.invokeMethod<bool>('later', {'path': path});
  // ignore: avoid_print
  print('MAJ fabrication $build, réseau gratuit $free, seule $alone');
}

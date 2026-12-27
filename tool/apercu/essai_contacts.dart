import 'package:colombe/services/contacts_reader.dart';
import 'package:colombe/services/phone_service.dart';
import 'package:colombe/services/device_files.dart';
import 'package:colombe/services/screen_share.dart';
import 'package:colombe/services/shown_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Essai automatique seulement : lit le répertoire et l'écrit dans le journal.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final page = GlobalKey();
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(key: page, child: const Text('Essai')),
      ),
    ),
  );
  await Future<void>.delayed(const Duration(seconds: 2));
  // Une photo, un son et un document vont dans le dossier COLOMBE.
  final icon = (await rootBundle.load('AssetManifest.bin')).buffer
      .asUint8List();
  for (final name in ['Essai.jpg', 'Essai.m4a', 'Essai.pdf']) {
    try {
      final place = await DeviceFiles.save(name, icon, ask: false);
      debugPrint('FICHIER $name : $place');
    } catch (error) {
      debugPrint('FICHIER $name ERREUR $error');
    }
  }
  final rows = await readContacts();
  final found = [
    for (final (name, phone) in rows ?? const <(String, String)>[])
      '$name ${PhoneService.normalize(phone, '+243')}',
  ];
  debugPrint('CONTACTS LUS ${rows == null ? 'refus' : found}');
  // L'écran partagé, d'abord dans COLOMBE, puis devant une autre application.
  await Future<void>.delayed(const Duration(seconds: 12));
  try {
    final screen = await SharedScreen.open(page.currentContext!);
    if (screen == null) return debugPrint('ECRAN refuse');
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final seen = await screen.look();
      if (seen == null) {
        debugPrint('ECRAN $i rien');
        continue;
      }
      final small = await fitImage(seen, 40000);
      debugPrint('ECRAN $i vu ${seen.length} envoye ${small.length}');
    }
    await screen.close();
    debugPrint('ECRAN FINI');
  } catch (error) {
    debugPrint('ECRAN ERREUR $error');
  }
}

import 'package:colombe/services/contacts_reader.dart';
import 'package:colombe/services/phone_service.dart';
import 'package:colombe/services/device_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Essai automatique seulement : lit le répertoire et l'écrit dans le journal.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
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
}

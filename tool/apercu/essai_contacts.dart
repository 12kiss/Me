import 'package:colombe/services/contacts_reader.dart';
import 'package:colombe/services/phone_service.dart';
import 'package:flutter/widgets.dart';

/// Essai automatique seulement : lit le répertoire et l'écrit dans le journal.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  await Future<void>.delayed(const Duration(seconds: 2));
  final rows = await readContacts();
  final found = [
    for (final (name, phone) in rows ?? const <(String, String)>[])
      '$name ${PhoneService.normalize(phone, '+243')}',
  ];
  debugPrint('CONTACTS LUS ${rows == null ? 'refus' : found}');
}

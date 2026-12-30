// Essai sur un Android simulé : la position et l'empreinte répondent pour de vrai.
import 'dart:async';

import 'package:colombe/services/finger_service.dart';
import 'package:colombe/services/place_reader.dart';
import 'package:flutter/widgets.dart';

void say(String text) => debugPrint('ESSAI $text');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  await Future<void>.delayed(const Duration(seconds: 3));
  say('empreinte possible : ${await FingerService.available()}');
  try {
    final place = await Place.read();
    say('position : ${place?.link}');
  } catch (error) {
    say('position : erreur $error');
  }
  if (await FingerService.available()) {
    say('empreinte demandee');
    say('empreinte ouverte : ${await FingerService.ask('COLOMBE', 'Code')}');
  }
  say('fini');
}

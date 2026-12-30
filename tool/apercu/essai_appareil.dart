// Essai sur un Android simulé : la position et l'empreinte répondent pour de vrai.
import 'dart:async';

import 'package:colombe/services/finger_service.dart';
import 'package:colombe/services/place_reader.dart';
import 'package:colombe/services/sound_route.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

void say(String text) => debugPrint('ESSAI $text');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  await Future<void>.delayed(const Duration(seconds: 3));
  try {
    final micro = await navigator.mediaDevices.getUserMedia({'audio': true});
    await SoundRoute.speaker(false);
    await Future<void>.delayed(const Duration(seconds: 3));
    say('son oreille');
    await Future<void>.delayed(const Duration(seconds: 6));
    await SoundRoute.speaker(true, lift: true);
    say('son enceintes : ${await SoundRoute.loud()}');
    await Future<void>.delayed(const Duration(seconds: 8));
    say('son toujours : ${await SoundRoute.loud()}');
    await micro.dispose();
    await SoundRoute.free();
    say('son rendu');
    await Future<void>.delayed(const Duration(seconds: 6));
  } catch (error) {
    say('son : erreur $error');
  }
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

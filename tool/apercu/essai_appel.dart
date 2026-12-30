// Fait arriver des appels d'essai, pour photographier l'écran d'appel d'Android.
import 'package:colombe/config/supabase_config.dart';
import 'package:colombe/services/notice_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _screen = MethodChannel('colombe/sonnerie');
void say(String text) => debugPrint('ESSAI $text');

Future<void> ring(String id, String name, {bool video = false}) =>
    _screen.invokeMethod<void>('ring', {
      'id': id,
      'number': noticeId('call:$id'),
      'title': name,
      'words': video ? 'Appel vidéo entrant' : 'Appel audio entrant',
      'answer': 'Répondre',
      'refuse': 'Refuser',
      'video': video,
      'left': 45000,
      // Un faux jeton : le serveur répond, et ne change rien.
      'url': '$supabaseUrl/rest/v1/rpc/colombe_device_refuse',
      'key': supabasePublishableKey,
      'token': 'essai',
    });

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ColoredBox(color: Color(0xFF123456)));
  say('plein écran : ${await _screen.invokeMethod<bool>('canFullScreen')}');
  for (final (id, name, video) in [
    ('un', 'Amina Essai', false),
    ('deux', 'Samuel Essai', true),
    ('trois', 'Appelant qui raccroche', false),
  ]) {
    await Future<void>.delayed(const Duration(seconds: 14));
    try {
      await ring(id, name, video: video);
      say('sonne $id');
    } catch (error) {
      say('erreur $error');
    }
    if (id == 'trois') {
      await Future<void>.delayed(const Duration(seconds: 8));
      await _screen.invokeMethod<void>('stop', {
        'id': id,
        'number': noticeId('call:$id'),
      });
      say('raccroche');
    }
    for (var i = 0; i < 16; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      final yes = await _screen.invokeMethod<String>('answered');
      if (yes != null) say('répondu $yes');
    }
  }
  say('fini');
}

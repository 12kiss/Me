import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un fond de discussion : deux ou trois couleurs douces, la nuit et le jour.
class ChatBackground {
  const ChatBackground(this.id, this.name, this.night, this.day);
  final String id, name;
  final List<Color> night, day;

  List<Color> colors({required bool light}) => light ? day : night;

  /// Vide : les couleurs du thème.
  static const theme = ChatBackground('theme', 'COLOMBE', [], []);
  static const photo = ChatBackground('photo', 'Ma photo', [], []);
  static const all = [
    theme,
    ChatBackground(
      'uni',
      'Uni',
      [Color(0xFF0D1220), Color(0xFF0D1220)],
      [Color(0xFFF3F5FA), Color(0xFFF3F5FA)],
    ),
    ChatBackground(
      'ocean',
      'Océan',
      [Color(0xFF0A2A43), Color(0xFF07182B)],
      [Color(0xFFD6ECFB), Color(0xFFEFF8FE)],
    ),
    ChatBackground(
      'lagon',
      'Lagon',
      [Color(0xFF0B3A40), Color(0xFF071E27)],
      [Color(0xFFCDF1EE), Color(0xFFEDFBFA)],
    ),
    ChatBackground(
      'foret',
      'Forêt',
      [Color(0xFF12352A), Color(0xFF0A1D19)],
      [Color(0xFFD5F0DF), Color(0xFFF0FAF3)],
    ),
    ChatBackground(
      'lavande',
      'Lavande',
      [Color(0xFF2A2352), Color(0xFF14122B)],
      [Color(0xFFE5DEFB), Color(0xFFF6F3FE)],
    ),
    ChatBackground(
      'crepuscule',
      'Crépuscule',
      [Color(0xFF3B2150), Color(0xFF1C1836), Color(0xFF0D1428)],
      [Color(0xFFFCE0E6), Color(0xFFEBE2FB), Color(0xFFE3ECFD)],
    ),
    ChatBackground(
      'corail',
      'Corail',
      [Color(0xFF43212E), Color(0xFF1D121E)],
      [Color(0xFFFFDFDA), Color(0xFFFFF4F1)],
    ),
    ChatBackground(
      'miel',
      'Miel',
      [Color(0xFF3A2A12), Color(0xFF1B150E)],
      [Color(0xFFFDEBC4), Color(0xFFFFF9EC)],
    ),
    ChatBackground(
      'ardoise',
      'Ardoise',
      [Color(0xFF27303F), Color(0xFF151B26)],
      [Color(0xFFDEE4EC), Color(0xFFF2F5F8)],
    ),
  ];

  static ChatBackground find(String? id) => id == photo.id
      ? photo
      : all.firstWhere((b) => b.id == id, orElse: () => theme);
}

typedef WallpaperChoice = ({ChatBackground look, bool drawings});

/// Le fond choisi, pour toutes les discussions ou pour une seule. Il reste sur
/// l'appareil : l'autre personne ne le voit pas.
class WallpaperService {
  static const _key = 'colombe_fond';
  static const _photoKey = 'colombe_fond_photo';
  static const WallpaperChoice _first = (
    look: ChatBackground.theme,
    drawings: true,
  );

  /// La clé vide est le choix pour toutes les discussions.
  static final choices = ValueNotifier<Map<String, WallpaperChoice>>(const {});
  static final photo = ValueNotifier<Uint8List?>(null);

  static WallpaperChoice of(String? chat) =>
      choices.value[chat] ?? choices.value[''] ?? _first;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved != null) {
        choices.value = {
          for (final entry in (jsonDecode(saved) as Map).entries)
            entry.key.toString(): (
              look: ChatBackground.find(entry.value['fond']?.toString()),
              drawings: entry.value['dessins'] != false,
            ),
        };
      }
      final picture = prefs.getString(_photoKey);
      if (picture != null) photo.value = base64Decode(picture);
    } catch (_) {
      // Un réglage illisible ne doit pas empêcher d'ouvrir COLOMBE.
    }
  }

  static Future<void> _save(Map<String, WallpaperChoice> next) async {
    choices.value = next;
    await (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode({
        for (final entry in next.entries)
          entry.key: {
            'fond': entry.value.look.id,
            'dessins': entry.value.drawings,
          },
      }),
    );
  }

  static Future<void> choose(String? chat, WallpaperChoice choice) =>
      _save({...choices.value, chat ?? '': choice});

  /// La discussion reprend le fond de toutes les autres.
  static Future<void> reset(String chat) =>
      _save({...choices.value}..remove(chat));

  static Future<void> setPhoto(Uint8List bytes) async {
    photo.value = bytes;
    await (await SharedPreferences.getInstance()).setString(
      _photoKey,
      base64Encode(bytes),
    );
  }
}

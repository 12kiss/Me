import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Photos, vocaux et documents rangés dans l'appareil, dans un dossier COLOMBE
/// que la personne retrouve sans ouvrir l'application.
abstract final class DeviceFiles {
  static const _channel = MethodChannel('colombe/files');
  static const _autoKey = 'colombe_device_files';
  static const _savedKey = 'colombe_device_saved';

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Un navigateur demande un geste de la personne pour chaque fichier.
  static bool get canAuto => !kIsWeb;

  static final auto = ValueNotifier(true);
  static Set<String>? _saved;

  static Future<bool> loadAuto() async => auto.value =
      canAuto &&
      ((await SharedPreferences.getInstance()).getBool(_autoKey) ?? true);

  static Future<void> setAuto(bool on) async {
    auto.value = on;
    await (await SharedPreferences.getInstance()).setBool(_autoKey, on);
  }

  /// Un nom que tous les appareils acceptent.
  static String cleanName(String name) {
    final clean = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (clean.isEmpty) return 'COLOMBE';
    return clean.length <= 90 ? clean : clean.substring(clean.length - 90);
  }

  static String mediaName(String id, String extension) {
    final kind = const {'jpg', 'jpeg', 'png', 'webp'}.contains(extension)
        ? 'Photo'
        : 'Vocal';
    final short = id.replaceAll('-', '');
    return 'COLOMBE $kind ${short.substring(0, short.length.clamp(0, 12))}.$extension';
  }

  static String mimeOf(String name) =>
      switch (name.split('.').last.toLowerCase()) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'm4a' => 'audio/mp4',
        'mp3' => 'audio/mpeg',
        'wav' => 'audio/x-wav',
        'webm' => 'audio/webm',
        'mp4' => 'video/mp4',
        'pdf' => 'application/pdf',
        'txt' => 'text/plain',
        _ => 'application/octet-stream',
      };

  /// Enregistre et dit où. Null si la personne a annulé ou refusé.
  static Future<String?> save(
    String name,
    Uint8List bytes, {
    bool ask = true,
  }) async {
    final clean = cleanName(name);
    if (_android) {
      return _channel.invokeMethod<String>('save', {
        'name': clean,
        'mime': mimeOf(clean),
        'bytes': bytes,
        'ask': ask,
      });
    }
    if (kIsWeb) {
      await FilePicker.saveFile(fileName: clean, bytes: bytes);
      return 'Téléchargements';
    }
    final root =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final s = Platform.pathSeparator;
    final folder = Directory('${root.path}${s}COLOMBE');
    await folder.create(recursive: true);
    final dot = clean.lastIndexOf('.');
    final base = dot > 0 ? clean.substring(0, dot) : clean;
    final end = dot > 0 ? clean.substring(dot) : '';
    var target = File('${folder.path}$s$clean');
    // Jamais par-dessus un autre fichier de la personne.
    for (var i = 2; await target.exists() && i < 1000; i++) {
      if (await target.length() == bytes.length) {
        return 'Téléchargements, COLOMBE';
      }
      target = File('${folder.path}$s$base ($i)$end');
    }
    await target.writeAsBytes(bytes, flush: true);
    return 'Téléchargements, COLOMBE';
  }

  /// Range un fichier reçu ou envoyé, une seule fois, sans rien demander.
  static Future<bool> keep(String id, String name, Uint8List bytes) async {
    try {
      if (!await loadAuto()) return false;
      final prefs = await SharedPreferences.getInstance();
      final saved = _saved ??= (prefs.getStringList(_savedKey) ?? const [])
          .toSet();
      if (!saved.add(id)) return true;
      try {
        if (await save(name, bytes, ask: false) == null) {
          saved.remove(id);
          return false;
        }
      } catch (_) {
        saved.remove(id);
        rethrow;
      }
      while (saved.length > 3000) {
        saved.remove(saved.first);
      }
      await prefs.setStringList(_savedKey, saved.toList());
      return true;
    } catch (_) {
      // Appareil plein ou accès refusé : le fichier reste dans COLOMBE.
      return false;
    }
  }
}

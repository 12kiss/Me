import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'every_row.dart';

/// Les photos d'école : privées, une par élève et par école.
class SchoolPhotos {
  static const bucket = 'school-photos';
  static final _bytes = <String, Uint8List>{};

  /// L'adresse de la photo de chaque élève que j'ai le droit de voir.
  static Future<Map<String, String>> of(String school) async => {
    for (final row in await everyRow(
      (from, to) => supabase
          .from('school_photos')
          .select('student_id, path')
          .eq('school_id', school)
          .order('student_id', ascending: true)
          .range(from, to),
    ))
      row['student_id'].toString(): row['path'].toString(),
  };

  static Future<Uint8List> load(String path) async =>
      _bytes[path] ??= await supabase.storage.from(bucket).download(path);

  /// Envoie [jpeg] et en fait la photo de l'élève. Rend sa nouvelle adresse.
  static Future<String> save(
    String school,
    String student,
    Uint8List jpeg,
  ) async {
    final path =
        '$school/$student/${DateTime.now().millisecondsSinceEpoch}.jpg';
    final storage = supabase.storage.from(bucket);
    await storage.uploadBinary(
      path,
      jpeg,
      fileOptions: const FileOptions(contentType: 'image/jpeg'),
    );
    final Object? old;
    try {
      old = await supabase.rpc(
        'colombe_school_photo',
        params: {'p_path': path},
      );
    } catch (_) {
      await storage.remove([path]);
      rethrow;
    }
    _bytes[path] = jpeg;
    if (old is String) {
      try {
        await storage.remove([old]);
      } catch (_) {
        // L'ancienne photo ne sert plus à rien : elle partira avec le compte.
      }
    }
    return path;
  }
}

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'campus.dart';

/// Une feuille photographiée ou un fichier choisi, avant l'envoi.
typedef WorkFile = ({String name, String type, Uint8List bytes});

const workTypes = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'pdf': 'application/pdf',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
};

/// Les copies des élèves : envoyées, puis lues par le professeur et le parent.
class SchoolWork {
  const SchoolWork(this.school);
  final String school;
  static const _bucket = 'school-work';
  static final _seen = <String, Uint8List>{};

  String get _me => supabase.auth.currentUser!.id;

  /// Envoie d'abord les fichiers, puis la réponse. Rien ne reste à moitié.
  Future<void> submit(
    String item, {
    String? submission,
    required String answer,
    required List<String> kept,
    required List<WorkFile> added,
  }) async {
    final storage = supabase.storage.from(_bucket), sent = <String>[];
    try {
      for (final (i, file) in added.indexed) {
        final name = file.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final short = name.length > 80
            ? name.substring(name.length - 80)
            : name;
        final path =
            '$school/$item/$_me/${DateTime.now().millisecondsSinceEpoch + i}_$short';
        await storage.uploadBinary(
          path,
          file.bytes,
          fileOptions: FileOptions(contentType: file.type),
        );
        sent.add(path);
      }
      final values = {
        'answer': answer,
        'files': [...kept, ...sent],
      };
      if (submission == null) {
        await supabase.from('school_submissions').insert({
          'school_id': school,
          'item_id': item,
          'student_id': _me,
          ...values,
        });
      } else {
        await supabase
            .from('school_submissions')
            .update(values)
            .eq('id', submission)
            .select()
            .single();
      }
    } catch (_) {
      if (sent.isNotEmpty) {
        try {
          await storage.remove(sent);
        } catch (_) {
          // Ces fichiers restent privés, sans copie qui les montre.
        }
      }
      rethrow;
    }
  }

  static bool isPicture(String path) =>
      RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(path);
  static String nameOf(String path) =>
      path.split('/').last.replaceFirst(RegExp(r'^\d+_'), '');

  static Future<Uint8List> load(String path) async =>
      _seen[path] ??= await supabase.storage.from(_bucket).download(path);

  static Future<void> save(String path) async =>
      FilePicker.saveFile(fileName: nameOf(path), bytes: await load(path));

  /// Marque une annonce ou un document comme lu.
  static Future<void> read(String item) async {
    try {
      await supabase
          .from('school_notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('item_id', item)
          .eq('user_id', supabase.auth.currentUser!.id)
          .isFilter('read_at', null);
    } catch (_) {
      // La lecture sera notée la prochaine fois.
    }
  }

  static Future<({int read, int total})> readers(String item) async {
    final found = await supabase.rpc(
      'colombe_item_readers',
      params: {'p_item': item},
    ) as Map;
    return (
      read: (found['read'] as num).toInt(),
      total: (found['total'] as num).toInt(),
    );
  }

  Future<List<Line>> events() async => List<Line>.from(
    await supabase
        .from('school_events')
        .select('id, title, description, starts_at, ends_at')
        .eq('school_id', school)
        .gte(
          'ends_at',
          DateTime.now()
              .subtract(const Duration(days: 1))
              .toUtc()
              .toIso8601String(),
        )
        .order('starts_at')
        .limit(100),
  );

  Future<void> saveEvent(
    String id,
    String title,
    String description,
    String starts,
    String ends,
  ) => supabase.rpc(
    'colombe_save_event',
    params: {
      'p_id': id,
      'p_school': school,
      'p_title': title,
      'p_description': description,
      'p_starts': starts,
      'p_ends': ends,
    },
  );

  Future<void> deleteEvent(String id) =>
      supabase.rpc('colombe_delete_event', params: {'p_id': id});

  Future<List<Line>> contacts(String student) async => List<Line>.from(
    await supabase.rpc(
      'colombe_child_contacts',
      params: {'p_school': school, 'p_student': student},
    ) as List,
  );
}

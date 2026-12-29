import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'every_row.dart';

typedef Line = Map<String, dynamic>;

/// Une phrase claire à la place d'une erreur de la base.
String campusError(Object error) {
  final text = error.toString();
  if (text.contains('attempts_reached')) {
    return 'Toutes les remises permises sont déjà utilisées.';
  }
  if (text.contains('permission_staff_only')) {
    return 'Cette permission est réservée au personnel de l’école.';
  }
  for (final (code, words) in const [
    ('term_closed', 'Cette période est clôturée : plus rien ne change.'),
    ('score_invalid', 'Une note dépasse le maximum ou n’est pas un nombre.'),
    ('max_too_low', 'Une note déjà donnée dépasse ce maximum.'),
    ('homework_linked', 'Cette épreuve suit un devoir : modifiez le devoir.'),
    ('assessment_invalid', 'Vérifiez le titre, la date et le maximum.'),
    ('student_invalid', 'Cet élève n’est plus dans la classe.'),
    ('roll_day', 'Choisissez un jour récent, pas un jour à venir.'),
    ('remark_invalid', 'Texte trop long : 400 lettres au plus.'),
    ('event_invalid', 'Vérifiez le titre et les heures.'),
    ('file_missing', 'Un fichier n’est pas arrivé. Réessayez.'),
    ('live_running', 'Un direct est déjà ouvert dans ce cours.'),
    ('live_groups', 'Choisissez de deux à huit groupes.'),
    ('live_waiting', 'Le professeur va te faire entrer.'),
    ('replay_consent', 'Il faut l’accord des personnes qu’on entend.'),
    ('FormatException', 'Ce fichier n’est pas accepté : 25 Mo au plus.'),
    ('live_ended', 'Ce direct est terminé.'),
    ('live_not_started', 'Ce direct n’a pas encore commencé.'),
    ('live_removed', 'Le professeur t’a fait sortir de ce direct.'),
    ('live_full', 'Ce direct est complet pour le moment.'),
    ('live_date', 'Choisissez une date à venir.'),
    ('live_', 'Le direct n’est pas disponible. Réessayez dans un instant.'),
  ]) {
    if (text.contains(code)) return words;
  }
  if (text.contains('row-level') ||
      text.contains('Forbidden') ||
      text.contains('42501')) {
    return 'Votre rôle ne permet pas cette action ici.';
  }
  if (text.contains('23505')) return 'Ce nom existe déjà.';
  if (text.contains('23503')) {
    return 'Cet élément est encore utilisé ailleurs.';
  }
  return 'Action impossible. Vérifiez la connexion, puis réessayez.';
}

/// Combien de leçons publiées sont terminées, de 0 à 1.
double courseProgress(Line course) {
  final all = (course['lessons'] as num?) ?? 0;
  return all == 0 ? 0 : ((course['done'] as num?) ?? 0) / all;
}

/// Les cours d'un établissement. La base décide seule de ce que chacun voit.
class Campus {
  const Campus(this.school);
  final String school;

  String get me => supabase.auth.currentUser?.id ?? '';

  Future<List<Line>> rows(String table) async => List<Line>.from(
    await supabase.from(table).select().eq('school_id', school),
  );

  Future<List<Line>> courses() async => List<Line>.from(
    await supabase.rpc('colombe_courses', params: {'p_school': school}) as List,
  );

  /// Les modules du cours, avec leurs leçons et qui les a terminées.
  Future<List<Line>> modules(String course) async {
    final list = List<Line>.from(
      await supabase
          .from('school_modules')
          .select('*, school_lessons(*, school_lesson_progress(student_id))')
          .eq('course_id', course)
          .order('position'),
    );
    for (final module in list) {
      (module['school_lessons'] as List).sort(
        (a, b) => (a['position'] as int).compareTo(b['position'] as int),
      );
    }
    return list;
  }

  Future<List<Line>> homework(String course) async => List<Line>.from(
    await supabase
        .from('school_items')
        .select()
        .eq('course_id', course)
        .order('created_at', ascending: false),
  );

  /// Annonces, leçons et documents publiés, du plus récent au plus ancien.
  Future<List<Line>> published() async => List<Line>.from(
    await supabase
        .from('school_items')
        .select()
        .eq('school_id', school)
        .eq('published', true)
        .inFilter('kind', ['announcement', 'lesson', 'resource'])
        .order('created_at', ascending: false)
        .limit(300),
  );

  Future<List<Line>> people(String course) async => List<Line>.from(
    await supabase.rpc('colombe_course_people', params: {'p_course': course})
        as List,
  );

  /// Les membres de l'école, avec leur nom.
  Future<List<Line>> members() async {
    final list = await rows('school_memberships');
    final names = <Line>[];
    for (final ids in packs([for (final m in list) m['user_id']], 100)) {
      names.addAll(
        await supabase
            .from('profiles')
            .select('id, display_name')
            .inFilter('id', ids),
      );
    }
    final byId = {for (final n in names) n['id']: n['display_name']};
    return [
      for (final m in list)
        {...m, 'name': m['registry_name'] ?? byId[m['user_id']] ?? ''},
    ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  }

  Future<Line> add(String table, Line values) async => await supabase
      .from(table)
      .insert({'school_id': school, ...values})
      .select()
      .single();

  Future<void> change(String table, String id, Line values) =>
      supabase.from(table).update(values).eq('id', id).select().single();

  Future<void> remove(String table, String id) =>
      supabase.from(table).delete().eq('id', id).select().single();

  Future<void> done(String lesson, bool value) async {
    if (value) {
      await supabase.from('school_lesson_progress').insert({
        'school_id': school,
        'lesson_id': lesson,
        'student_id': me,
      });
    } else {
      await supabase
          .from('school_lesson_progress')
          .delete()
          .eq('lesson_id', lesson)
          .eq('student_id', me);
    }
  }

  Stream<List<Line>> messages(String course) => supabase
      .from('school_course_messages')
      .stream(primaryKey: ['id'])
      .eq('course_id', course)
      .order('created_at', ascending: false)
      .limit(100);

  Future<void> send(String course, String body) =>
      supabase.from('school_course_messages').insert({
        'school_id': school,
        'course_id': course,
        'sender_id': me,
        'body': body,
      });

  Future<void> read(String course) =>
      supabase.rpc('colombe_course_read', params: {'p_course': course});

  Future<List<Line>> lives(String course) async => List<Line>.from(
    await supabase
        .from('school_live_sessions')
        .select()
        .eq('course_id', course)
        .order('starts_at', ascending: false)
        .limit(60),
  );

  Future<String> openLive(String course, String title, String? starts) async =>
      (await supabase.rpc(
        'colombe_live_open',
        params: {'p_course': course, 'p_title': title, 'p_starts': starts},
      )).toString();

  Future<void> startLive(String session) =>
      supabase.rpc('colombe_live_start', params: {'p_session': session});

  /// Entrer, donner le micro, faire sortir ou terminer : le serveur vérifie.
  Future<Line> live(String session, String act, [String? user]) async =>
      Line.from(
        (await supabase.functions.invoke(
              'colombe-live',
              body: {'session': session, 'act': act, 'user': ?user},
            )).data
            as Map,
      );

  Future<Line> beat(String session) async => Line.from(
    await supabase.rpc('colombe_live_beat', params: {'p_session': session})
        as Map,
  );

  Future<void> hand(String session, bool up) => supabase.rpc(
    'colombe_live_hand',
    params: {'p_session': session, 'p_up': up},
  );

  Future<List<Line>> livePeople(String session) async => List<Line>.from(
    await supabase.rpc('colombe_live_people', params: {'p_session': session})
        as List,
  );

  /// Frapper à la porte : `in`, `waiting`, `soon`, `out` ou `ended`.
  Future<String> knock(String session) async => (await supabase.rpc(
    'colombe_live_knock',
    params: {'p_session': session},
  )).toString();

  Future<void> waiting(String session, bool on) => supabase.rpc(
    'colombe_live_waiting',
    params: {'p_session': session, 'p_on': on},
  );

  Future<void> admit(String session, [String? user]) => supabase.rpc(
    'colombe_live_admit',
    params: {'p_session': session, 'p_user': user},
  );

  Future<void> groups(String session, int count) => supabase.rpc(
    'colombe_live_groups',
    params: {'p_session': session, 'p_count': count},
  );

  Future<void> group(String session, String user, int group) => supabase.rpc(
    'colombe_live_group',
    params: {'p_session': session, 'p_user': user, 'p_group': group},
  );

  Future<void> caption(String session, String words, String lang) =>
      supabase.rpc(
        'colombe_live_caption',
        params: {'p_session': session, 'p_body': words, 'p_lang': lang},
      );

  Future<List<Line>> captions(String session, String lang, int after) async =>
      List<Line>.from(
        await supabase.rpc(
          'colombe_captions',
          params: {'p_session': session, 'p_lang': lang, 'p_after': after},
        ) as List,
      );

  /// Faux quand la limite de traduction du jour est atteinte.
  Future<bool> translateCaptions(String session, String lang) async {
    try {
      await supabase.functions.invoke(
        'colombe-sous-titres',
        body: {'session': session, 'lang': lang},
      );
      return true;
    } on FunctionException catch (error) {
      return error.status != 429;
    }
  }

  Future<void> replay(String session, {String? url, String? path}) =>
      supabase.rpc(
        'colombe_live_replay',
        params: {
          'p_session': session,
          'p_url': url,
          'p_path': path,
          'p_consent': true,
        },
      );

  /// Les questions d'un cours, la plus active d'abord.
  Future<List<Line>> forum(String course, String query, int offset) async =>
      List<Line>.from(
        await supabase.rpc(
          'colombe_forum',
          params: {'p_course': course, 'p_query': query, 'p_offset': offset},
        ) as List,
      );

  Future<Line> question(String id) async => Line.from(
    await supabase.rpc('colombe_question', params: {'p_id': id}) as Map,
  );

  Future<void> ask(String id, String course, String title, String body) =>
      supabase.rpc(
        'colombe_ask',
        params: {
          'p_id': id,
          'p_course': course,
          'p_title': title,
          'p_body': body,
        },
      );

  Future<void> answer(String id, String question, String body) => supabase.rpc(
    'colombe_answer',
    params: {'p_id': id, 'p_question': question, 'p_body': body},
  );

  Future<void> forumAct(String act, String question, [String? answer]) =>
      supabase.rpc(
        'colombe_forum_act',
        params: {'p_act': act, 'p_question': question, 'p_answer': answer},
      );

  /// Envoie un fichier dans l'espace de l'école. Rend son adresse.
  Future<String> upload(
    String owner,
    String name,
    Uint8List bytes,
    String type,
  ) async {
    final clean = name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final path =
        '$school/$owner/$me/${DateTime.now().millisecondsSinceEpoch}_$clean';
    await supabase.storage
        .from('school-files')
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: type));
    return path;
  }

  Future<void> discard(String path) async {
    try {
      await supabase.storage.from('school-files').remove([path]);
    } catch (_) {
      // Personne ne peut l'ouvrir : il ne gêne pas.
    }
  }

  /// Choisit un fichier de l'appareil, 25 Mo au plus. Null si on renonce.
  static Future<({String name, Uint8List bytes, String type})?> pick(
    Map<String, String> types,
  ) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: types.keys.toList(),
    );
    if (files.isEmpty) return null;
    final file = files.single;
    final bytes = await file.readAsBytes();
    final type = types[file.extension?.toLowerCase()];
    if (type == null || bytes.lengthInBytes > 26214400) {
      throw const FormatException('file');
    }
    return (name: file.name, bytes: bytes, type: type);
  }

  static const paperTypes = _types;
  static const audioTypes = {
    'm4a': 'audio/mp4',
    'mp3': 'audio/mpeg',
    'aac': 'audio/aac',
    'webm': 'audio/webm',
  };
  static const replayTypes = {'mp4': 'video/mp4', ...audioTypes};

  Future<void> opened(String document) =>
      supabase.rpc('colombe_library_open', params: {'p_document': document});

  Future<void> permit(
    String user,
    String permission,
    String effect, {
    String? classId,
    String? faculty,
  }) => supabase.rpc(
    'colombe_school_permit',
    params: {
      'p_school': school,
      'p_user': user,
      'p_permission': permission,
      'p_effect': effect,
      'p_class': classId,
      'p_faculty': faculty,
    },
  );

  Future<Line> journal() async => Line.from(
    await supabase.rpc('colombe_school_journal', params: {'p_school': school})
        as Map,
  );

  static const _types = {
    'pdf': 'application/pdf',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'mp4': 'video/mp4',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  };

  /// Joint un fichier à une leçon ou à un document. Faux si rien n'est choisi.
  Future<bool> attach(String table, String id) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: _types.keys.toList(),
    );
    if (files.isEmpty) return false;
    final file = files.single;
    final Uint8List bytes = await file.readAsBytes();
    final mime = _types[file.extension?.toLowerCase()];
    if (mime == null || bytes.lengthInBytes > 26214400) {
      throw const FormatException('file');
    }
    final name = file.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final path =
        '$school/$id/$me/${DateTime.now().microsecondsSinceEpoch}_$name';
    final bucket = supabase.storage.from('school-files');
    await bucket.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mime),
    );
    try {
      await change(table, id, {'object_path': path});
    } catch (_) {
      await bucket.remove([path]);
      rethrow;
    }
    return true;
  }

  Future<void> download(String path) async {
    final bytes = await supabase.storage.from('school-files').download(path);
    await FilePicker.saveFile(fileName: path.split('/').last, bytes: bytes);
  }
}

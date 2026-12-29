import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'campus.dart';

/// Les décisions de fin d'année, comme on les dit dans une délibération.
const decisions = {
  'passed': 'Admis',
  'deliberated': 'Admis après délibération',
  'second_session': 'Deuxième session',
  'repeat': 'Reprend l’année',
  'leaves': 'Quitte l’école',
};

/// La proposition selon les points ; la direction décide toujours.
String? proposed(Object? percent) => switch (num.tryParse('$percent')) {
  null => null,
  final n when n >= 50 => 'passed',
  _ => 'repeat',
};

String planError(Object error) {
  final detail = error is PostgrestException ? '${error.details ?? ''}' : '';
  final text = error.toString();
  for (final (code, words) in const [
    ('class_busy', 'La classe a déjà un cours à cette heure'),
    ('teacher_busy', 'Ce professeur a déjà un cours à cette heure'),
    ('room_busy', 'Cette salle est déjà prise à cette heure'),
  ]) {
    if (text.contains(code)) return '$words : $detail';
  }
  for (final (code, words) in const [
    ('slot_invalid', 'Vérifiez la matière et les heures.'),
    ('decision_missing', 'Donnez d’abord une décision à chaque élève.'),
    ('decision_published', 'Ces décisions sont publiées : rouvrez-les.'),
    ('decision_invalid', 'Une décision ou une remarque n’est pas juste.'),
    ('already_moved', 'Des élèves sont déjà passés dans leur classe.'),
    ('class_invalid', 'Choisissez une classe de la nouvelle année.'),
    ('year_invalid', 'La nouvelle année commence après l’ancienne.'),
    ('year_exists', 'Une année existe déjà à ces dates ou avec ce nom.'),
  ]) {
    if (text.contains(code)) return words;
  }
  return campusError(error);
}

/// L'emploi du temps et la fin d'année. La base vérifie chaque conflit.
class SchoolPlan {
  const SchoolPlan(this.school);
  final String school;

  /// Sans classe : mes cours, ou ceux de mes enfants.
  Future<Line> timetable([String? klass]) async => Line.from(
    await supabase.rpc(
      'colombe_timetable',
      params: {'p_school': school, 'p_class': klass},
    ) as Map,
  );

  Future<void> saveSlot(Line slot) =>
      supabase.rpc('colombe_save_slot', params: slot);

  Future<void> deleteSlot(String id) =>
      supabase.rpc('colombe_delete_slot', params: {'p_id': id});

  Future<Line> yearEnd(String klass) async => Line.from(
    await supabase.rpc('colombe_year_end', params: {'p_class': klass}) as Map,
  );

  Future<void> decide(String klass, List<Line> rows) => supabase.rpc(
    'colombe_save_decisions',
    params: {'p_class': klass, 'p_rows': rows},
  );

  Future<void> publish(String klass, {bool reopen = false}) => supabase.rpc(
    'colombe_publish_decisions',
    params: {'p_class': klass, 'p_open': reopen},
  );

  Future<Line> promote(String klass, String? next, String? again) async =>
      Line.from(
        await supabase.rpc(
          'colombe_promote',
          params: {'p_class': klass, 'p_next': next, 'p_repeat': again},
        ) as Map,
      );

  Future<Line> newYear(Line values) async => Line.from(
    await supabase.rpc(
      'colombe_new_year',
      params: {'p_school': school, ...values},
    ) as Map,
  );
}

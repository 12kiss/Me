import '../config/supabase_config.dart';
import 'campus.dart';

/// L'état d'un mémoire, comme on le dit.
const thesisStates = {
  'proposed': 'Sujet proposé',
  'accepted': 'En rédaction',
  'refused': 'Sujet à revoir',
  'submitted': 'Déposé',
  'defended': 'Défendu',
};

String universityError(Object error) {
  final text = error.toString();
  for (final (code, words) in const [
    ('course_closed', 'Ce cours ne prend pas d’inscription.'),
    ('course_full', 'Ce cours est complet.'),
    ('course_too_many', 'Tu as déjà quinze demandes qui attendent.'),
    ('course_invalid', 'Vérifiez les places et les crédits.'),
    ('thesis_exists', 'Tu as déjà un mémoire en cours.'),
    ('thesis_invalid', 'Vérifiez le titre, la date et la note.'),
    ('question_invalid', 'Écris un titre de cinq lettres au moins.'),
    ('too_many', 'C’est beaucoup d’un coup. Réessaie plus tard.'),
  ]) {
    if (text.contains(code)) return words;
  }
  return campusError(error);
}

/// Inscriptions, crédits et mémoires. La base vérifie qui peut quoi.
class University {
  const University(this.school);
  final String school;

  Future<dynamic> _call(String name, Map<String, dynamic> params) =>
      supabase.rpc(name, params: params);

  Future<List<Line>> catalog() async => List<Line>.from(
    await _call('colombe_course_catalog', {'p_school': school}),
  );
  Future<void> register(String course, bool on) =>
      _call('colombe_course_register', {'p_course': course, 'p_on': on});

  Future<Line> desk(String course) async =>
      Line.from(await _call('colombe_course_desk', {'p_course': course}));
  Future<void> decide(String course, String student, bool yes) => _call(
    'colombe_course_decide',
    {'p_course': course, 'p_student': student, 'p_accept': yes},
  );
  Future<void> settings(String course, bool open, int? seats, num? credits) =>
      _call('colombe_course_settings', {
        'p_course': course,
        'p_open': open,
        'p_seats': seats,
        'p_credits': credits,
      });
  Future<void> saveResults(String course, List<Line> rows, bool publish) =>
      _call('colombe_save_course_results', {
        'p_course': course,
        'p_rows': rows,
        'p_publish': publish,
      });

  Future<Line> record(String student) async => Line.from(
    await _call('colombe_credit_record', {
      'p_school': school,
      'p_student': student,
    }),
  );

  Future<Line> theses() async =>
      Line.from(await _call('colombe_theses', {'p_school': school}));
  Future<Line> thesis(String id) async =>
      Line.from(await _call('colombe_thesis', {'p_id': id}));
  Future<void> saveThesis(
    String id,
    String title,
    String about,
    String? supervisor,
  ) => _call('colombe_save_thesis', {
    'p_id': id,
    'p_school': school,
    'p_title': title,
    'p_about': about,
    'p_supervisor': supervisor,
  });
  Future<void> thesisState(
    String id,
    String state, {
    String? day,
    num? score,
  }) => _call('colombe_thesis_state', {
    'p_id': id,
    'p_state': state,
    'p_day': day,
    'p_score': score,
  });
  Future<void> thesisNote(
    String id,
    String thesis,
    String body,
    String? path,
  ) => _call('colombe_thesis_note', {
    'p_id': id,
    'p_thesis': thesis,
    'p_body': body,
    'p_path': path,
  });
}

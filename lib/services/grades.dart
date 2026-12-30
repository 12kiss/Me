import '../config/supabase_config.dart';
import 'campus.dart';
import 'school_offline.dart';

/// Les sortes d'épreuves, dans l'ordre où on les propose.
const assessmentKinds = {
  'quiz': 'Interrogation',
  'homework': 'Devoir',
  'oral': 'Oral',
  'practical': 'Pratique',
  'exam': 'Examen',
};

/// La conduite, comme sur les bulletins.
const conducts = {
  'E': 'Excellente',
  'TB': 'Très bonne',
  'B': 'Bonne',
  'AB': 'Assez bonne',
  'M': 'Médiocre',
  'MA': 'Mauvaise',
};

/// 12.50 devient « 12,5 » ; rien devient un tiret.
String points(Object? value) {
  final n = num.tryParse(value?.toString() ?? '');
  if (n == null) return '—';
  return n
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceFirst('.', ',');
}

/// « 12,5 » ou « 12.5 » : le nombre écrit par le professeur, s'il est permis.
num? readMark(String text, num max) {
  final n = num.tryParse(text.trim().replaceAll(',', '.'));
  return n == null || n < 0 || n > max ? null : n;
}

/// Les cotes, l'appel et les bulletins. La base calcule et vérifie tout.
class Grades {
  const Grades(this.school);
  final String school;

  Future<dynamic> _call(String name, Map<String, dynamic> params) =>
      supabase.rpc(name, params: params);

  Future<Line> desk() async =>
      await SchoolOffline.read('colombe_school_desk', {'p_school': school});

  Future<Line> book(String klass, String subject, String term) async =>
      await SchoolOffline.read('colombe_gradebook', {
        'p_class': klass,
        'p_subject': subject,
        'p_term': term,
      });

  Future<void> saveAssessment(Line row) =>
      SchoolOffline.write('colombe_save_assessment', row, '${row['p_title']}');

  Future<void> deleteAssessment(String id) =>
      _call('colombe_delete_assessment', {'p_id': id});

  /// [label] dit de quoi il s'agit, si l'envoi doit attendre une décision.
  Future<void> saveMarks(
    String assessment,
    List<Line> rows, [
    String label = 'Notes',
  ]) => SchoolOffline.write('colombe_save_marks', {
    'p_assessment': assessment,
    'p_rows': rows,
  }, label);

  Future<void> saveRemark(
    String klass,
    String term,
    String student,
    String? subject,
    String body, [
    String? conduct,
  ]) => _call('colombe_save_remark', {
    'p_class': klass,
    'p_term': term,
    'p_student': student,
    'p_subject': subject,
    'p_body': body,
    'p_conduct': conduct,
  });

  Future<Line> roll(String klass, String day) async => await SchoolOffline.read(
    'colombe_roll',
    {'p_class': klass, 'p_day': day},
  );

  Future<void> saveRoll(
    String klass,
    String day,
    List<Line> rows, [
    String label = 'Appel',
  ]) => SchoolOffline.write('colombe_save_roll', {
    'p_class': klass,
    'p_day': day,
    'p_rows': rows,
  }, label);

  Future<Line> results(String klass, String term) async => Line.from(
    await _call('colombe_class_results', {'p_class': klass, 'p_term': term}),
  );

  Future<void> publish(String klass, String term) =>
      _call('colombe_publish_reports', {'p_class': klass, 'p_term': term});

  Future<void> close(String term, bool closed) =>
      _call('colombe_close_term', {'p_term': term, 'p_closed': closed});

  Future<void> setHead(String klass, String? teacher) =>
      _call('colombe_set_head', {'p_class': klass, 'p_user': teacher});

  Future<List<Line>> program(String klass) async =>
      List<Line>.from(await _call('colombe_program', {'p_class': klass}));

  Future<void> saveProgram(List<String> classes, List<Line> rows) =>
      _call('colombe_save_program', {'p_classes': classes, 'p_rows': rows});

  Future<List<Line>> marks(String student) async => List<Line>.from(
    await _call('colombe_student_marks', {
      'p_school': school,
      'p_student': student,
    }),
  );

  /// Les lignes d'un ou de plusieurs bulletins, matière par matière.
  Future<Map<String, List<Line>>> reportLines(List<String> reports) async {
    final found = <String, List<Line>>{};
    if (reports.isEmpty) return found;
    for (var i = 0; i < reports.length; i += 40) {
      final rows = await supabase
          .from('school_report_lines')
          .select()
          .inFilter('report_id', reports.skip(i).take(40).toList())
          .order('position')
          .order('subject');
      for (final row in rows) {
        (found[row['report_id'].toString()] ??= []).add(row);
      }
    }
    return found;
  }
}

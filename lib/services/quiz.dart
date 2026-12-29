import '../config/supabase_config.dart';
import 'campus.dart';

const quizKinds = {
  'one': 'Une bonne réponse',
  'many': 'Plusieurs bonnes réponses',
  'text': 'Réponse à écrire',
};

String quizError(Object error) {
  final text = error.toString();
  for (final (code, words) in const [
    (
      'quiz_started',
      'Des élèves ont commencé : les questions ne changent plus. Corrigez une réponse dans les résultats.',
    ),
    (
      'quiz_late',
      'Le temps est fini. Demande un nouvel essai à ton professeur.',
    ),
    ('quiz_invalid', 'Vérifiez les questions, les réponses et les points.'),
  ]) {
    if (text.contains(code)) return words;
  }
  return campusError(error);
}

/// Ce qui manque à une question, en mots simples. Null quand tout est bon.
String? questionProblem(Line q) {
  final answer = (q['answer'] as List?) ?? const [];
  final choices = (q['choices'] as List?) ?? const [];
  if ('${q['body'] ?? ''}'.trim().isEmpty) return 'Écrivez la question.';
  if (q['kind'] == 'text') {
    return answer.isEmpty ? 'Écrivez la bonne réponse.' : null;
  }
  if (choices.length < 2) return 'Écrivez au moins deux choix.';
  if (answer.isEmpty) return 'Touchez la bonne réponse.';
  return null;
}

/// « 4:05 », le temps qui reste.
String clock(Duration left) {
  final s = left.isNegative ? 0 : left.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Un quiz se corrige dans la base : l'appareil de l'élève n'a pas les réponses.
class Quizzes {
  const Quizzes();

  Future<Line> open(String item, [String? student]) async => Line.from(
    await supabase.rpc(
      'colombe_quiz',
      params: {'p_item': item, 'p_student': student},
    ) as Map,
  );

  Future<void> save(Line values) =>
      supabase.rpc('colombe_save_quiz', params: values);

  Future<void> start(String item) =>
      supabase.rpc('colombe_quiz_start', params: {'p_item': item});

  Future<Line> submit(String item, Line answers) async => Line.from(
    await supabase.rpc(
      'colombe_quiz_submit',
      params: {'p_item': item, 'p_answers': answers},
    ) as Map,
  );

  Future<void> again(String item, String student) => supabase.rpc(
    'colombe_quiz_again',
    params: {'p_item': item, 'p_student': student},
  );

  Future<void> fix(String question, List<Object> answer) => supabase.rpc(
    'colombe_quiz_fix',
    params: {'p_question': question, 'p_answer': answer},
  );
}

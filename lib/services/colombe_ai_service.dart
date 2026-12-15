import '../config/supabase_config.dart';

class ColombeAiService {
  static Future<String> ask(String prompt) async {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {'prompt': prompt},
    );
    final data = response.data;
    if (data is Map && data['answer'] is String) {
      return (data['answer'] as String).trim();
    }
    throw StateError('Réponse IA invalide.');
  }
}

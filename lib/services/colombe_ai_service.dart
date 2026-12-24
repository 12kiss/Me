import '../config/supabase_config.dart';

class ColombeAiService {
  /// [history] : les derniers échanges, pour que l'assistant suive la leçon.
  static Future<String> ask(
    String prompt, {
    List<Map<String, String>> history = const [],
  }) async {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {'prompt': prompt, 'history': history},
    );
    final data = response.data;
    if (data is Map && data['answer'] is String) {
      return (data['answer'] as String).trim();
    }
    throw StateError('Réponse IA invalide.');
  }
}

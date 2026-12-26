import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';

/// Une photo ou un document que l'élève montre à l'assistant.
class AiFile {
  const AiFile._(this.kind, this.name, this.bytes);
  final String kind;
  final String name;
  final Uint8List bytes;

  static const extensions = ['pdf', 'txt', 'jpg', 'jpeg', 'png', 'webp'];
  static const maxBytes = 4 * 1024 * 1024;

  factory AiFile.photo(Uint8List jpeg) => AiFile._('image', 'Photo', jpeg);

  /// Un PDF ou un texte. Les photos passent par [AiFile.photo].
  factory AiFile.document(String name, Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const FormatException('size');
    }
    final pdf =
        bytes.length > 4 && String.fromCharCodes(bytes.take(4)) == '%PDF';
    if (!pdf && !name.toLowerCase().endsWith('.txt')) {
      throw const FormatException('type');
    }
    return AiFile._(pdf ? 'pdf' : 'text', name, bytes);
  }

  Map<String, String> toJson() => {
    'kind': kind,
    'name': name,
    'data': kind == 'text'
        ? utf8.decode(bytes, allowMalformed: true)
        : base64Encode(bytes),
  };
}

class ColombeAiService {
  /// [history] : les derniers échanges, pour que l'assistant suive la leçon.
  static Future<String> ask(
    String prompt, {
    List<Map<String, String>> history = const [],
    AiFile? file,
  }) async {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {
        'prompt': prompt,
        'history': history,
        if (file != null) 'file': file.toJson(),
      },
    );
    final data = response.data;
    if (data is Map && data['answer'] is String) {
      return (data['answer'] as String).trim();
    }
    throw StateError('Réponse IA invalide.');
  }
}

/// Une voix de l'assistant, au choix de la personne.
typedef AiVoice = ({String id, String name, String about});

class AiVoiceService {
  static const voices = <AiVoice>[
    (id: 'marin', name: 'Claire', about: 'Douce et naturelle'),
    (id: 'cedar', name: 'Horizon', about: 'Grave et posée'),
    (id: 'coral', name: 'Soleil', about: 'Vive et joyeuse'),
  ];
  static const _key = 'colombe_ai_voice';

  static Future<AiVoice> chosen() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    return voices.firstWhere((v) => v.id == saved, orElse: () => voices.first);
  }

  static Future<void> choose(AiVoice voice) async =>
      (await SharedPreferences.getInstance()).setString(_key, voice.id);

  /// Ouvre la conversation vocale : rend la réponse de connexion et la durée permise.
  static Future<({String sdp, Duration limit})> open(
    String offer,
    AiVoice voice,
  ) async {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {'sdp': offer, 'voice': voice.id},
    );
    final data = response.data as Map;
    return (
      sdp: data['sdp'] as String,
      limit: Duration(seconds: (data['seconds'] as num? ?? 300).toInt()),
    );
  }
}

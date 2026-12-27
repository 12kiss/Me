import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../widgets/ai_links.dart';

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

/// Un bout de la réponse. [question] : ce que l'assistant a compris d'un message audio.
/// [chat] : la discussion gardée, pour y revenir.
/// [links] : les vrais liens trouvés sur Internet. [searching] : elle est en train de chercher.
typedef AiPiece = ({
  String? question,
  String text,
  String? chat,
  List<AiLink> links,
  bool searching,
});

class ColombeAiService {
  /// Réveille le serveur dès que la page s'ouvre : la première réponse arrive plus vite.
  static Future<void> warm() async {
    try {
      await supabase.functions.invoke('colombe-ai', body: {'ping': true});
    } catch (_) {
      // Sans réseau, la question le dira.
    }
  }

  /// La réponse arrive mot après mot. Arrêter l'écoute arrête aussi l'assistant.
  /// [history] : les derniers échanges, pour que l'assistant suive la leçon.
  static Stream<AiPiece> ask(
    String prompt, {
    List<Map<String, String>> history = const [],
    AiFile? file,
    String? chat,
    ({Uint8List bytes, String type})? audio,
  }) async* {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {
        'prompt': prompt,
        'history': history,
        'stream': true,
        'pictures': true,
        'keep': true,
        'web': true,
        'chat': ?chat,
        if (file != null) 'file': file.toJson(),
        if (audio != null)
          'audio': {'type': audio.type, 'data': base64Encode(audio.bytes)},
      },
    );
    final data = response.data;
    if (data is Map && data['answer'] is String) {
      yield (
        question: data['question']?.toString(),
        text: (data['answer'] as String).trim(),
        chat: data['chat']?.toString(),
        links: readLinks(data['links']),
        searching: false,
      );
      return;
    }
    if (data is! Stream<List<int>>) throw StateError('Réponse IA invalide.');
    yield* readAnswer(data);
  }

  /// Pendant une conversation à voix haute : une explication courte et des liens.
  static Future<({String text, List<AiLink> links})> find(
    String subject,
  ) async {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {'find': subject},
    );
    final data = response.data as Map;
    return (
      text: data['answer']?.toString() ?? '',
      links: readLinks(data['links']),
    );
  }

  /// Une image créée à partir d'une description, et le nombre qui reste aujourd'hui.
  static Future<({Uint8List bytes, int left})> draw(String description) async {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {'image': description},
    );
    final data = response.data as Map;
    return (
      bytes: base64Decode(data['image'] as String),
      left: (data['remaining'] as num? ?? 0).toInt(),
    );
  }

  /// Une leçon en écrans, avec des dessins et une question.
  static Future<Map<String, dynamic>> lesson({
    required String subject,
    required String topic,
    required String level,
    String? course,
  }) async {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {
        'lesson': {
          'subject': subject,
          'topic': topic,
          'level': level,
          'course': ?course,
        },
      },
    );
    return Map<String, dynamic>.from((response.data as Map)['lesson'] as Map);
  }

  /// Le plan d'un cours complet, chapitre par chapitre.
  static Future<Map<String, dynamic>> plan({
    required String subject,
    required String topic,
    required String level,
  }) async {
    final response = await supabase.functions.invoke(
      'colombe-ai',
      body: {
        'lesson': {
          'subject': subject,
          'topic': topic,
          'level': level,
          'plan': true,
        },
      },
    );
    return Map<String, dynamic>.from((response.data as Map)['lesson'] as Map);
  }

  static Stream<AiPiece> readAnswer(Stream<List<int>> bytes) async* {
    await for (final line
        in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data: ')) continue;
      final event = jsonDecode(line.substring(6)) as Map<String, dynamic>;
      if (event['error'] != null) throw StateError('colombe-ai');
      if (event['done'] == true) return;
      yield (
        question: event['question']?.toString(),
        text: event['t']?.toString() ?? '',
        chat: event['chat']?.toString(),
        links: readLinks(event['links']),
        searching: event['searching'] == true,
      );
    }
  }
}

/// Une voix de l'assistant, au choix de la personne.
typedef AiVoice = ({String id, String name, String about, String group});

class AiVoiceService {
  static const voices = <AiVoice>[
    (id: 'marin', name: 'Claire', about: 'Douce et naturelle', group: 'Femmes'),
    (id: 'coral', name: 'Soleil', about: 'Vive et joyeuse', group: 'Femmes'),
    (id: 'cedar', name: 'Horizon', about: 'Grave et posée', group: 'Hommes'),
    (id: 'ash', name: 'Gabriel', about: 'Chaleureuse et sûre', group: 'Hommes'),
    (id: 'echo', name: 'Félix', about: 'Claire et calme', group: 'Hommes'),
    (
      id: 'shimmer',
      name: 'Léa',
      about: 'Légère et souriante',
      group: 'Jeunes filles',
    ),
    (
      id: 'sage',
      name: 'Inès',
      about: 'Fraîche et tranquille',
      group: 'Jeunes filles',
    ),
    (
      id: 'enfant',
      name: 'Petit Oiseau',
      about: 'Une petite voix d’enfant, imitée par l’IA',
      group: 'Enfant',
    ),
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
      body: {'sdp': offer, 'voice': voice.id, 'keep': true, 'web': true},
    );
    final data = response.data as Map;
    return (
      sdp: data['sdp'] as String,
      limit: Duration(seconds: (data['seconds'] as num? ?? 300).toInt()),
    );
  }
}

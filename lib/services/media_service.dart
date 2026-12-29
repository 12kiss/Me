import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'device_files.dart';
import 'message_outbox_service.dart';

const maxVoiceDuration = Duration(minutes: 5);

/// Une photo ou un vocal en cours d'envoi. Reste à l'écran jusqu'à son arrivée.
class OutgoingMedia {
  OutgoingMedia({
    required this.kind,
    required this.bytes,
    required this.contentType,
    this.caption = '',
    this.durationMs,
    this.wave = const [],
    this.width,
    this.height,
    this.replyTo,
  }) : clientMessageId = MessageOutboxService.newClientMessageId(),
       createdAt = DateTime.now().toUtc();

  final String clientMessageId;
  final DateTime createdAt;
  final String kind;
  final Uint8List bytes;
  final String contentType;
  final String caption;
  final int? durationMs;
  final List<int> wave;
  final int? width;
  final int? height;
  final String? replyTo;
  bool failed = false;

  String get body => caption.isNotEmpty
      ? caption
      : kind == 'photo'
      ? '📷 Photo'
      : '🎤 Message vocal';

  String get extension => switch (contentType) {
    'image/jpeg' => 'jpg',
    'audio/webm' => 'webm',
    _ => 'm4a',
  };

  Map<String, dynamic> toRow(String conversationId, String senderId) => {
    'id': 'local_$clientMessageId',
    'client_message_id': clientMessageId,
    'conversation_id': conversationId,
    'sender_id': senderId,
    'body': body,
    'reply_to': replyTo,
    'created_at': createdAt.toIso8601String(),
    'delivery_state': 'pending',
    'failed': failed,
    'media': {
      'kind': kind,
      'path': 'local.$extension',
      'size': bytes.length,
      'duration_ms': durationMs,
      'wave': wave,
      'width': width,
      'height': height,
    },
  };
}

/// Les fichiers reçus et envoyés, gardés dans l'espace privé de l'application.
/// Dans un navigateur, ils restent en mémoire le temps de la visite.
class MediaStore {
  static final Map<String, Uint8List> _memory = {};
  static String? _root;

  static bool _safe(String value) =>
      RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value);

  static Future<File?> file(String messageId, String extension) async {
    final user = supabase.auth.currentUser?.id;
    if (kIsWeb || user == null || !_safe(messageId) || !_safe(extension)) {
      return null;
    }
    _root ??= (await getApplicationSupportDirectory()).path;
    final s = Platform.pathSeparator;
    return File('$_root${s}medias$s$user$s$messageId.$extension');
  }

  static Future<Uint8List?> read(String messageId, String extension) async {
    if (_memory[messageId] case final bytes?) return bytes;
    final target = await file(messageId, extension);
    return target != null && await target.exists()
        ? await target.readAsBytes()
        : null;
  }

  static Future<void> write(
    String messageId,
    String extension,
    Uint8List bytes,
  ) async {
    final target = await file(messageId, extension);
    if (target == null) {
      if (_memory.length >= 30) _memory.remove(_memory.keys.first);
      _memory[messageId] = bytes;
      return;
    }
    await target.parent.create(recursive: true);
    // Un arrêt brutal ne laisse pas de fichier à moitié écrit.
    final partial = File('${target.path}.part');
    await partial.writeAsBytes(bytes, flush: true);
    await partial.rename(target.path);
  }

  static Future<void> delete(String messageId) async {
    _memory.remove(messageId);
    for (final extension in const ['jpg', 'png', 'webp', 'm4a', 'webm']) {
      final target = await file(messageId, extension);
      if (target != null && await target.exists()) await target.delete();
    }
  }
}

class MediaGone implements Exception {
  const MediaGone();
}

class MediaService {
  static final Map<String, Future<Uint8List>> _loading = {};

  static Map<String, dynamic>? of(Map<String, dynamic> message) =>
      message['media'] is Map && message['deleted_at'] == null
      ? Map<String, dynamic>.from(message['media'] as Map)
      : null;

  static String extensionOf(Map<String, dynamic> media) =>
      media['path'].toString().split('.').last.toLowerCase();

  /// Lit la copie de l'appareil, ou la télécharge une seule fois.
  static Future<Uint8List> load(Map<String, dynamic> message) {
    final id = message['id'].toString();
    return _loading[id] ??= _load(id, of(message)!).whenComplete(() {
      unawaited(Future.microtask(() => _loading.remove(id)));
    });
  }

  static Future<Uint8List> _load(String id, Map<String, dynamic> media) async {
    final extension = extensionOf(media);
    final local = await MediaStore.read(id, extension);
    if (local != null) return local;
    if (media['gone'] == true) throw const MediaGone();
    final bytes = await supabase.storage
        .from('${media['bucket'] ?? 'colombe-files'}')
        .download(media['path'].toString());
    await MediaStore.write(id, extension, bytes);
    unawaited(
      DeviceFiles.keep(id, DeviceFiles.mediaName(id, extension), bytes),
    );
    if (!kIsWeb && media['bucket'] == null) {
      // Seulement une fois le fichier vraiment gardé dans cet appareil.
      unawaited(
        supabase
            .rpc('colombe_media_received', params: {'p_message': id})
            .then((_) {}, onError: (Object _) {}),
      );
    }
    return bytes;
  }

  static Future<bool> isLocal(Map<String, dynamic> message) async {
    final media = of(message);
    return media != null &&
        await MediaStore.read(message['id'].toString(), extensionOf(media)) !=
            null;
  }

  /// Envoie le fichier puis le message. Peut être relancé sans doublon.
  static Future<String> send(String conversationId, OutgoingMedia media) async {
    final user = supabase.auth.currentUser!.id;
    final path =
        '$conversationId/$user/${media.clientMessageId}.${media.extension}';
    try {
      await supabase.storage
          .from('colombe-files')
          .uploadBinary(
            path,
            media.bytes,
            fileOptions: FileOptions(contentType: media.contentType),
          );
    } on StorageException catch (error) {
      final known =
          error.statusCode == '409' ||
          error.message.toLowerCase().contains('exists');
      if (!known) rethrow;
    }
    final id = (await supabase.rpc(
      'colombe_send_media',
      params: {
        'p_conversation_id': conversationId,
        'p_client_message_id': media.clientMessageId,
        'p_path': path,
        'p_kind': media.kind,
        'p_caption': media.caption,
        'p_duration_ms': media.durationMs,
        'p_wave': media.wave,
        'p_width': media.width,
        'p_height': media.height,
        'p_reply_to': media.replyTo,
      },
    )).toString();
    try {
      await MediaStore.write(id, media.extension, media.bytes);
    } catch (_) {
      // Appareil plein : le fichier reste lisible depuis le serveur.
    }
    unawaited(
      DeviceFiles.keep(
        id,
        DeviceFiles.mediaName(id, media.extension),
        media.bytes,
      ),
    );
    return id;
  }

  static Future<void> removeRemote(String path) async {
    try {
      await supabase.storage.from('colombe-files').remove([path]);
    } catch (_) {
      // Déjà illisible pour les autres : la base a retiré le partage.
    }
  }

  /// Efface du serveur mes fichiers que tout le monde a reçus.
  static Future<void> clean() async {
    if (kIsWeb) return;
    try {
      final rows = await supabase.rpc('colombe_media_to_clean') as List;
      final paths = [for (final row in rows) row.toString()];
      if (paths.isEmpty) return;
      await supabase.storage.from('colombe-files').remove(paths);
      await supabase.rpc('colombe_media_cleaned', params: {'p_paths': paths});
    } catch (_) {
      // Nouvel essai à la prochaine ouverture.
    }
  }

  static String friendlyError(Object error) {
    final text = '$error';
    if (text.contains('media_daily_limit')) {
      return 'Limite de 100 Mo par jour atteinte. Réessayez demain.';
    }
    if (text.contains('media_not_allowed')) {
      return 'Ce fichier n’est pas accepté.';
    }
    if (text.contains('wait_reply')) {
      return 'Les photos et les vocaux s’ouvrent après sa première réponse.';
    }
    if (text.contains('announcements_only')) {
      return 'Seule la direction publie ici.';
    }
    if (error is PostgrestException && error.code == '42501') {
      return 'Cette discussion n’accepte pas de nouveaux messages.';
    }
    return 'Envoi impossible. Touchez le message pour réessayer.';
  }
}

/// Réduit la photo et enlève ses informations cachées, comme le lieu de prise de vue.
Future<OutgoingMedia> preparePhoto(
  Uint8List source, {
  String caption = '',
  String? replyTo,
  int maxSide = 1600,
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(source);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final largest = width > height ? width : height;
      if (largest <= maxSide) {
        return ui.TargetImageSize(width: width, height: height);
      }
      return ui.TargetImageSize(
        width: (width * maxSide / largest).round().clamp(1, maxSide),
        height: (height * maxSide / largest).round().clamp(1, maxSide),
      );
    },
  );
  final frame = (await codec.getNextFrame()).image;
  final width = frame.width;
  final height = frame.height;
  final pixels = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
  frame.dispose();
  codec.dispose();
  if (pixels == null) throw StateError('Photo illisible.');
  final jpeg = await compute(encodePhoto, (
    pixels: pixels.buffer.asUint8List(),
    width: width,
    height: height,
  ));
  return OutgoingMedia(
    kind: 'photo',
    bytes: jpeg,
    contentType: 'image/jpeg',
    caption: caption,
    width: width,
    height: height,
    replyTo: replyTo,
  );
}

Uint8List encodePhoto(({Uint8List pixels, int width, int height}) source) =>
    img.encodeJpg(
      img.Image.fromBytes(
        width: source.width,
        height: source.height,
        bytes: source.pixels.buffer,
        bytesOffset: source.pixels.offsetInBytes,
        numChannels: 4,
      ).convert(numChannels: 3),
      quality: 80,
    );

/// 48 barres de 0 à 100, à partir des niveaux du micro en décibels (de -160 à 0).
List<int> waveFrom(List<double> levels, {int bars = 48}) {
  if (levels.isEmpty) return const [];
  final count = levels.length < bars ? levels.length : bars;
  return [
    for (var i = 0; i < count; i++)
      () {
        final start = i * levels.length ~/ count;
        final end = (i + 1) * levels.length ~/ count;
        final peak = levels
            .sublist(start, end > start ? end : start + 1)
            .reduce((a, b) => a > b ? a : b);
        if (peak.isNaN || peak.isInfinite) return 4;
        return ((peak + 50) * 2).round().clamp(4, 100);
      }(),
  ];
}

String clockLabel(Duration value) =>
    '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

/// Le micro donne un fichier sur téléphone et Windows, une adresse interne dans un navigateur.
Future<Uint8List> readRecording(String path) async {
  if (kIsWeb) return http.readBytes(Uri.parse(path));
  final file = File(path);
  final bytes = await file.readAsBytes();
  await file.delete();
  return bytes;
}

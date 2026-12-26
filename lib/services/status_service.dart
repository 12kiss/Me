import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'message_outbox_service.dart';

const statusReactions = ['❤️', '🔥', '👏', '😂'];

class StatusItem {
  const StatusItem({
    required this.id,
    required this.userId,
    required this.name,
    required this.kind,
    required this.body,
    required this.createdAt,
    this.mine = false,
    this.seen = false,
    this.path,
    this.reaction,
    this.avatarUrl,
    this.avatarDesign,
    this.durationMs,
    this.views = 0,
  });

  factory StatusItem.fromRow(Map<String, dynamic> row) => StatusItem(
    id: row['id'].toString(),
    userId: row['user_id'].toString(),
    name: row['name']?.toString() ?? 'Membre',
    kind: row['kind'].toString(),
    body: row['body']?.toString() ?? '',
    createdAt: DateTime.parse(row['created_at'].toString()).toLocal(),
    mine: row['mine'] == true,
    seen: row['seen'] == true,
    path: row['path']?.toString(),
    reaction: row['reaction']?.toString(),
    avatarUrl: row['avatar_url']?.toString(),
    avatarDesign: (row['avatar_design'] as num?)?.toInt(),
    durationMs: (row['duration_ms'] as num?)?.toInt(),
    views: (row['views'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String userId;
  final String name;
  final String kind;
  final String body;
  final DateTime createdAt;
  final bool mine;
  final bool seen;
  final String? path;
  final String? reaction;
  final String? avatarUrl;
  final int? avatarDesign;
  final int? durationMs;
  final int views;

  String get summary {
    final label = switch (kind) {
      'photo' => '📷 Photo',
      'voice' => '🎤 Voix',
      'music' => '🎵 Musique',
      'video' => '🎬 Vidéo',
      _ => '',
    };
    if (label.isEmpty) return body;
    return body.isEmpty ? label : '$label · $body';
  }
}

/// Tous les statuts d'une même personne, du plus ancien au plus récent.
class StatusThread {
  const StatusThread(this.items);
  final List<StatusItem> items;
  StatusItem get last => items.last;
  bool get mine => last.mine;

  /// Un trait par statut autour de la photo.
  List<bool> get ring => [for (final item in items) !mine && !item.seen];
  bool get allSeen => items.every((item) => item.seen);

  /// On reprend au premier statut pas encore vu.
  int get firstUnseen {
    final index = items.indexWhere((item) => !item.seen);
    return index < 0 ? 0 : index;
  }
}

/// Les miens d'abord, puis les nouveaux, puis ceux déjà vus.
List<StatusThread> groupStatuses(List<StatusItem> items) {
  final byUser = <String, List<StatusItem>>{};
  for (final item in items) {
    byUser.putIfAbsent(item.userId, () => []).add(item);
  }
  final threads = [
    for (final group in byUser.values)
      StatusThread(group..sort((a, b) => a.createdAt.compareTo(b.createdAt))),
  ];
  int rank(StatusThread thread) => thread.mine
      ? 0
      : thread.allSeen
      ? 2
      : 1;
  return threads..sort((a, b) {
    final order = rank(a).compareTo(rank(b));
    return order != 0 ? order : b.last.createdAt.compareTo(a.last.createdAt);
  });
}

String statusAge(DateTime from, DateTime now) {
  final age = now.difference(from);
  if (age.inMinutes < 1) return 'À l’instant';
  if (age.inHours < 1) return 'Il y a ${age.inMinutes} min';
  return 'Il y a ${age.inHours} h';
}

/// Le vrai format, lu dans le fichier : le nom peut tromper.
String? videoType(Uint8List bytes) {
  if (bytes.length < 12) return null;
  if (bytes[0] == 0x1A &&
      bytes[1] == 0x45 &&
      bytes[2] == 0xDF &&
      bytes[3] == 0xA3) {
    return 'video/webm';
  }
  if (String.fromCharCodes(bytes, 4, 8) != 'ftyp') return null;
  return String.fromCharCodes(bytes, 8, 10) == 'qt'
      ? 'video/quicktime'
      : 'video/mp4';
}

abstract final class StatusService {
  static const _bucket = 'colombe-statuts';

  /// Vrai s'il reste un statut à regarder.
  static final fresh = ValueNotifier(false);

  static Future<List<StatusThread>> load() async {
    final rows = await supabase.rpc('colombe_status_feed') as List;
    final threads = groupStatuses([
      for (final row in rows)
        StatusItem.fromRow(Map<String, dynamic>.from(row as Map)),
    ]);
    fresh.value = threads.any((thread) => !thread.mine && !thread.allSeen);
    return threads;
  }

  static Future<void> publish({
    required String kind,
    String body = '',
    Uint8List? bytes,
    String? contentType,
    int? durationMs,
  }) async {
    final id = MessageOutboxService.newClientMessageId();
    String? path;
    if (bytes != null) {
      final extension = switch (contentType) {
        'image/jpeg' => 'jpg',
        'audio/mpeg' => 'mp3',
        'audio/webm' || 'video/webm' => 'webm',
        'audio/wav' => 'wav',
        'audio/aac' => 'aac',
        'video/mp4' => 'mp4',
        'video/quicktime' => 'mov',
        _ => 'm4a',
      };
      path = '${supabase.auth.currentUser!.id}/$id.$extension';
      await supabase.storage
          .from(_bucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType),
          );
    }
    try {
      await supabase.rpc(
        'colombe_publish_status',
        params: {
          'p_id': id,
          'p_kind': kind,
          'p_body': body,
          'p_path': path,
          'p_duration_ms': durationMs,
        },
      );
    } catch (_) {
      if (path != null) await _erase([path]);
      rethrow;
    }
  }

  static Future<String> url(String path) =>
      supabase.storage.from(_bucket).createSignedUrl(path, 3600);

  static Future<void> see(String id, [String? reaction]) => supabase.rpc(
    'colombe_see_status',
    params: {'p_id': id, 'p_reaction': reaction},
  );

  static Future<List<Map<String, dynamic>>> viewers(String id) async =>
      List<Map<String, dynamic>>.from(
        await supabase.rpc('colombe_status_viewers', params: {'p_id': id})
            as List,
      );

  static Future<void> report(String id) =>
      supabase.rpc('colombe_report_status', params: {'p_id': id});

  static Future<void> delete(String id) async {
    final path = await supabase.rpc(
      'colombe_delete_status',
      params: {'p_id': id},
    );
    if (path != null) await _erase([path.toString()]);
  }

  static Future<void> _erase(List<String> paths) async {
    try {
      await supabase.storage.from(_bucket).remove(paths);
    } catch (_) {
      // Le fichier est déjà invisible pour les autres.
    }
  }

  /// Efface mes statuts de plus de 24 heures, fichiers compris.
  static Future<void> clean() async {
    try {
      final rows = await supabase.rpc('colombe_status_to_clean') as List;
      if (rows.isNotEmpty) {
        await supabase.storage.from(_bucket).remove([
          for (final row in rows) row.toString(),
        ]);
      }
      await supabase.rpc('colombe_status_cleaned');
    } catch (_) {
      // Nouvel essai à la prochaine ouverture.
    }
  }

  static String friendlyError(Object error) {
    final text = '$error';
    if (text.contains('status_limit')) {
      return 'Limite de 30 statuts par jour atteinte.';
    }
    if (text.contains('status_file') || text.contains('mime')) {
      return 'Ce fichier n’est pas accepté, ou il est trop lourd.';
    }
    if (text.contains('status_not_available')) {
      return 'Ce statut n’est plus disponible.';
    }
    return 'Action impossible. Vérifiez votre connexion.';
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'calendar.dart';
import 'device_files.dart';

const int maxConversationFileBytes = 25 * 1024 * 1024;
const String colombeFilesBucket = 'colombe-files';

class ConversationAttachment {
  final String id;
  final String conversationId;
  final String objectPath;
  final String fileName;
  final String contentType;
  final int sizeBytes;
  final DateTime createdAt;
  final String? conversationTitle;

  const ConversationAttachment({
    required this.id,
    required this.conversationId,
    required this.objectPath,
    required this.fileName,
    required this.contentType,
    required this.sizeBytes,
    required this.createdAt,
    this.conversationTitle,
  });

  factory ConversationAttachment.fromMap(Map<String, dynamic> row) {
    final conversation = row['conversations'];
    return ConversationAttachment(
      id: row['id'].toString(),
      conversationId: row['conversation_id'].toString(),
      objectPath: row['object_path'].toString(),
      fileName: row['file_name'].toString(),
      contentType: row['content_type'].toString(),
      sizeBytes: (row['size_bytes'] as num).toInt(),
      createdAt: DateTime.parse(row['created_at'].toString()).toLocal(),
      conversationTitle: conversation is Map
          ? conversation['title']?.toString()
          : null,
    );
  }
}

class LearningResource {
  final String id;
  final String title;
  final String description;
  final String objectPath;
  final String fileName;
  final String contentType;
  final DateTime createdAt;
  final bool published;

  const LearningResource({
    required this.id,
    required this.title,
    required this.description,
    required this.objectPath,
    required this.fileName,
    required this.contentType,
    required this.createdAt,
    this.published = true,
  });

  factory LearningResource.fromMap(Map<String, dynamic> row) =>
      LearningResource(
        id: row['id'].toString(),
        title: row['title'].toString(),
        description: row['description']?.toString() ?? '',
        objectPath: row['object_path'].toString(),
        fileName: row['file_name'].toString(),
        contentType: row['content_type']?.toString() ?? 'application/pdf',
        createdAt: DateTime.parse(row['created_at'].toString()).toLocal(),
        published: row['published'] == null ? true : row['published'] == true,
      );
}

class LearningExercise {
  final String id;
  final String title;
  final String instructions;
  final DateTime? dueAt;
  final String? resourceTitle;
  final String? myAnswer;
  final DateTime? mySubmittedAt;
  final bool published;

  const LearningExercise({
    required this.id,
    required this.title,
    required this.instructions,
    this.dueAt,
    this.resourceTitle,
    this.myAnswer,
    this.mySubmittedAt,
    this.published = true,
  });

  factory LearningExercise.fromMap(Map<String, dynamic> row) {
    final resource = row['learning_resources'];
    return LearningExercise(
      id: row['id'].toString(),
      title: row['title'].toString(),
      instructions: row['instructions'].toString(),
      dueAt: DateTime.tryParse(row['due_at']?.toString() ?? '')?.toLocal(),
      resourceTitle: resource is Map ? resource['title']?.toString() : null,
      myAnswer: row['my_answer']?.toString(),
      mySubmittedAt: DateTime.tryParse(row['my_submitted_at']?.toString() ?? '')
          ?.toLocal(),
      published: row['published'] == null ? true : row['published'] == true,
    );
  }
}

class LearningExerciseSubmission {
  final String userId;
  final String studentName;
  final String answer;
  final DateTime submittedAt;

  const LearningExerciseSubmission({
    required this.userId,
    required this.studentName,
    required this.answer,
    required this.submittedAt,
  });
}

class SchoolEvent {
  final String id;
  final String title;
  final String description;
  final DateTime startsAt;
  final DateTime endsAt;
  final String? userId;
  final bool isShared;

  const SchoolEvent({
    required this.id,
    required this.title,
    required this.description,
    required this.startsAt,
    required this.endsAt,
    this.userId,
    this.isShared = false,
  });

  factory SchoolEvent.fromMap(Map<String, dynamic> row) => SchoolEvent(
    id: row['id'].toString(),
    title: row['title'].toString(),
    description: row['description']?.toString() ?? '',
    startsAt: DateTime.parse(row['starts_at'].toString()).toLocal(),
    endsAt: DateTime.parse(row['ends_at'].toString()).toLocal(),
    userId: row['user_id']?.toString(),
    isShared: row['is_shared'] == true,
  );
}

class OfflineContent {
  final String id;
  final String title;
  final String fileName;
  final String contentType;
  final String localPath;
  final DateTime savedAt;

  const OfflineContent({
    required this.id,
    required this.title,
    required this.fileName,
    required this.contentType,
    required this.localPath,
    required this.savedAt,
  });

  factory OfflineContent.fromMap(Map<String, dynamic> row) => OfflineContent(
    id: row['id'] as String,
    title: row['title'] as String,
    fileName: row['fileName'] as String,
    contentType: row['contentType'] as String,
    localPath: row['localPath'] as String,
    savedAt: DateTime.parse(row['savedAt'] as String),
  );

  Map<String, String> toMap() => {
    'id': id,
    'title': title,
    'fileName': fileName,
    'contentType': contentType,
    'localPath': localPath,
    'savedAt': savedAt.toUtc().toIso8601String(),
  };
}

class ProductContentService {
  static String get _offlineKey {
    final userId = supabase.auth.currentUser?.id ?? 'signed-out';
    return 'colombe_offline_content_$userId';
  }

  static Future<List<ConversationAttachment>> listConversationAttachments(
    String conversationId,
  ) async {
    final rows = await supabase
        .from('conversation_attachments')
        .select(
          'id, conversation_id, object_path, file_name, content_type, size_bytes, created_at',
        )
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: false);
    return rows
        .map((row) => ConversationAttachment.fromMap(row))
        .toList(growable: false);
  }

  static Future<List<ConversationAttachment>> listAllAttachments() async {
    final rows = await supabase
        .from('conversation_attachments')
        .select(
          'id, conversation_id, object_path, file_name, content_type, size_bytes, created_at, conversations(title)',
        )
        .order('created_at', ascending: false);
    return rows
        .map((row) => ConversationAttachment.fromMap(row))
        .toList(growable: false);
  }

  static Future<List<LearningResource>> listLearningResources() async {
    final rows = await supabase
        .from('learning_resources')
        .select(
          'id, title, description, object_path, file_name, content_type, created_at, published',
        )
        .eq('published', true)
        .order('created_at', ascending: false);
    return rows.map((row) => LearningResource.fromMap(row)).toList();
  }

  static Future<List<LearningResource>> listAllLearningResources() async {
    final rows = await supabase
        .from('learning_resources')
        .select(
          'id, title, description, object_path, file_name, content_type, created_at, published',
        )
        .order('created_at', ascending: false);
    return rows.map((row) => LearningResource.fromMap(row)).toList();
  }

  static Future<List<LearningExercise>> listAllLearningExercises() async {
    final rows = await supabase
        .from('learning_exercises')
        .select(
          'id, title, instructions, due_at, published, learning_resources(title)',
        )
        .order('created_at', ascending: false);
    return rows.map((row) => LearningExercise.fromMap(row)).toList();
  }

  static Future<LearningResource> publishLearningResource({
    required String title,
    required String description,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (bytes.isEmpty || bytes.length > maxConversationFileBytes) {
      throw ArgumentError('Le PDF doit faire entre 1 octet et 25 Mo.');
    }
    if (!fileName.toLowerCase().endsWith('.pdf')) {
      throw ArgumentError(
        'Seuls les fichiers PDF sont acceptés pour les cours.',
      );
    }
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw StateError('Connexion requise.');
    final objectPath = 'courses/${_uniqueName(fileName)}';
    await supabase.storage
        .from(colombeFilesBucket)
        .uploadBinary(
          objectPath,
          bytes,
          fileOptions: const FileOptions(
            contentType: 'application/pdf',
            upsert: false,
          ),
        );
    try {
      final row = await supabase
          .from('learning_resources')
          .insert({
            'title': title.trim(),
            'description': description.trim(),
            'object_path': objectPath,
            'file_name': fileName,
            'content_type': 'application/pdf',
            'published': true,
            'created_by': userId,
          })
          .select(
            'id, title, description, object_path, file_name, content_type, created_at',
          )
          .single();
      return LearningResource.fromMap(row);
    } catch (_) {
      await supabase.storage.from(colombeFilesBucket).remove([objectPath]);
      rethrow;
    }
  }

  static Future<void> setLearningResourcePublished(
    String id,
    bool published,
  ) async {
    await supabase
        .from('learning_resources')
        .update({'published': published})
        .eq('id', id);
  }

  static Future<void> deleteLearningResource(LearningResource resource) async {
    await supabase.from('learning_resources').delete().eq('id', resource.id);
    await supabase.storage.from(colombeFilesBucket).remove([
      resource.objectPath,
    ]);
  }

  static Future<List<LearningExercise>> listLearningExercises() async {
    final rows = await supabase
        .from('learning_exercises')
        .select('id, title, instructions, due_at, learning_resources(title)')
        .eq('published', true)
        .order('due_at');
    if (rows.isEmpty) return const [];
    final userId = supabase.auth.currentUser?.id;
    final ids = rows.map((row) => row['id'].toString()).toList();
    final submissions = userId == null
        ? <dynamic>[]
        : await supabase
              .from('learning_exercise_submissions')
              .select('exercise_id, answer, submitted_at')
              .inFilter('exercise_id', ids)
              .eq('user_id', userId);
    final byExercise = {
      for (final row in submissions) row['exercise_id'].toString(): row,
    };
    return rows.map((row) {
      final submission = byExercise[row['id'].toString()];
      return LearningExercise.fromMap({
        ...row,
        'my_answer': submission?['answer'],
        'my_submitted_at': submission?['submitted_at'],
      });
    }).toList();
  }

  static Future<void> submitExerciseAnswer(
    String exerciseId,
    String answer,
  ) async {
    final userId = supabase.auth.currentUser?.id;
    final cleanAnswer = answer.trim();
    if (userId == null) throw StateError('Connexion requise.');
    if (cleanAnswer.isEmpty || cleanAnswer.length > 10000) {
      throw ArgumentError(
        'La réponse doit contenir entre 1 et 10 000 caractères.',
      );
    }
    await supabase.from('learning_exercise_submissions').upsert({
      'exercise_id': exerciseId,
      'user_id': userId,
      'answer': cleanAnswer,
      'submitted_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'exercise_id,user_id');
  }

  static Future<List<LearningExerciseSubmission>> listExerciseSubmissions(
    String exerciseId,
  ) async {
    final rows = await supabase
        .from('learning_exercise_submissions')
        .select('user_id, answer, submitted_at')
        .eq('exercise_id', exerciseId)
        .order('submitted_at', ascending: false);
    if (rows.isEmpty) return const [];
    final userIds = rows
        .map((row) => row['user_id'].toString())
        .toSet()
        .toList();
    final profiles = await supabase
        .from('profiles')
        .select('id, display_name')
        .inFilter('id', userIds);
    final names = {
      for (final profile in profiles)
        profile['id'].toString():
            profile['display_name']?.toString() ?? 'Élève',
    };
    return rows
        .map(
          (row) => LearningExerciseSubmission(
            userId: row['user_id'].toString(),
            studentName: names[row['user_id'].toString()] ?? 'Élève',
            answer: row['answer'].toString(),
            submittedAt: DateTime.parse(row['submitted_at'].toString())
                .toLocal(),
          ),
        )
        .toList();
  }

  static Future<void> publishLearningExercise({
    required String title,
    required String instructions,
    String? resourceId,
    DateTime? dueAt,
  }) async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw StateError('Connexion requise.');
    await supabase.from('learning_exercises').insert({
      'title': title.trim(),
      'instructions': instructions.trim(),
      'resource_id': resourceId,
      'due_at': dueAt?.toUtc().toIso8601String(),
      'published': true,
      'created_by': userId,
    });
  }

  static Future<void> setLearningExercisePublished(
    String id,
    bool published,
  ) async {
    await supabase
        .from('learning_exercises')
        .update({'published': published})
        .eq('id', id);
  }

  static Future<void> deleteLearningExercise(String id) async {
    await supabase.from('learning_exercises').delete().eq('id', id);
  }

  static Future<void> saveSharedSchoolEvent({
    String? id,
    required String title,
    required String description,
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw StateError('Connexion requise.');
    final values = {
      'title': title.trim(),
      'description': description.trim(),
      'starts_at': startsAt.toUtc().toIso8601String(),
      'ends_at': endsAt.toUtc().toIso8601String(),
      'user_id': null,
      'is_shared': true,
      'created_by': userId,
    };
    if (id == null) {
      await supabase.from('school_events').insert(values);
    } else {
      await supabase.from('school_events').update(values).eq('id', id);
    }
    CalendarService.changes.value++;
  }

  static Future<List<SchoolEvent>> listSchoolEvents({DateTime? from}) async {
    var query = supabase
        .from('school_events')
        .select(
          'id, title, description, starts_at, ends_at, user_id, is_shared',
        );
    if (from != null) {
      query = query.gte('ends_at', from.toUtc().toIso8601String());
    }
    final rows = await query.order('starts_at');
    return rows.map((row) => SchoolEvent.fromMap(row)).toList();
  }

  static Future<void> saveSchoolEvent({
    String? id,
    required String title,
    required String description,
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw StateError('Connexion requise.');
    final values = {
      'title': title.trim(),
      'description': description.trim(),
      'starts_at': startsAt.toUtc().toIso8601String(),
      'ends_at': endsAt.toUtc().toIso8601String(),
      'user_id': userId,
      'is_shared': false,
    };
    if (id == null) {
      await supabase.from('school_events').insert(values);
    } else {
      await supabase.from('school_events').update(values).eq('id', id);
    }
    CalendarService.changes.value++;
  }

  static Future<void> deleteSchoolEvent(String id) async {
    await supabase.from('school_events').delete().eq('id', id);
    CalendarService.changes.value++;
  }

  static Future<ConversationAttachment> uploadConversationFile({
    required String conversationId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  }) async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw StateError('Connexion requise.');
    if (bytes.isEmpty || bytes.length > maxConversationFileBytes) {
      throw ArgumentError('Le fichier doit faire entre 1 octet et 25 Mo.');
    }
    final path = '$conversationId/$userId/${_uniqueName(fileName)}';
    await supabase.storage
        .from(colombeFilesBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: false),
        );
    try {
      final row = await supabase
          .from('conversation_attachments')
          .insert({
            'conversation_id': conversationId,
            'uploader_id': userId,
            'object_path': path,
            'file_name': fileName,
            'content_type': contentType,
            'size_bytes': bytes.length,
          })
          .select(
            'id, conversation_id, object_path, file_name, content_type, size_bytes, created_at',
          )
          .single();
      return ConversationAttachment.fromMap(row);
    } catch (_) {
      await supabase.storage.from(colombeFilesBucket).remove([path]);
      rethrow;
    }
  }

  static Future<Uint8List> download(String objectPath) async =>
      supabase.storage.from(colombeFilesBucket).download(objectPath);

  static Future<void> cacheOffline({
    required String id,
    required String title,
    required String fileName,
    required String contentType,
    required String objectPath,
  }) async {
    final bytes = await download(objectPath);
    if (kIsWeb) {
      if (bytes.length > 2 * 1024 * 1024) {
        throw StateError('La copie web est limitée à 2 Mo par fichier.');
      }
      final prefs = await SharedPreferences.getInstance();
      final key = 'web:$_offlineKey:${_safeName(id)}';
      if (!await prefs.setString(key, base64Encode(bytes))) {
        throw StateError('Stockage du navigateur indisponible.');
      }
      final saved = await listOfflineContent();
      final next = [
        for (final item in saved)
          if (item.id != id) item,
        OfflineContent(
          id: id,
          title: title,
          fileName: fileName,
          contentType: contentType,
          localPath: key,
          savedAt: DateTime.now().toUtc(),
        ),
      ];
      await prefs.setString(
        _offlineKey,
        jsonEncode(next.map((item) => item.toMap()).toList()),
      );
      return;
    }
    final root = await getApplicationSupportDirectory();
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}colombe_offline',
    );
    await directory.create(recursive: true);
    final localFileName = '${_safeName(id)}_${_safeName(fileName)}';
    final file = File(
      '${directory.path}${Platform.pathSeparator}$localFileName',
    );
    await file.writeAsBytes(bytes, flush: true);
    // Aussi dans le dossier COLOMBE de l'appareil.
    unawaited(DeviceFiles.keep(id, fileName, bytes));

    final prefs = await SharedPreferences.getInstance();
    final saved = await listOfflineContent();
    final next = [
      for (final item in saved)
        if (item.id != id) item,
      OfflineContent(
        id: id,
        title: title,
        fileName: fileName,
        contentType: contentType,
        localPath: file.path,
        savedAt: DateTime.now().toUtc(),
      ),
    ];
    await prefs.setString(
      _offlineKey,
      jsonEncode(next.map((item) => item.toMap()).toList()),
    );
  }

  static Future<List<OfflineContent>> listOfflineContent() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_offlineKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final items = decoded
          .map(
            (value) =>
                OfflineContent.fromMap(Map<String, dynamic>.from(value as Map)),
          )
          .where(
            (item) => kIsWeb
                ? prefs.containsKey(item.localPath)
                : File(item.localPath).existsSync(),
          )
          .toList();
      return items;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> removeOfflineContent(OfflineContent item) async {
    final prefs = await SharedPreferences.getInstance();
    if (kIsWeb) {
      await prefs.remove(item.localPath);
    } else {
      final file = File(item.localPath);
      if (await file.exists()) await file.delete();
    }
    final remaining = (await listOfflineContent())
        .where((saved) => saved.id != item.id)
        .map((saved) => saved.toMap())
        .toList();
    await prefs.setString(_offlineKey, jsonEncode(remaining));
  }

  static Future<Uint8List?> readWebOffline(OfflineContent item) async {
    if (!kIsWeb) return null;
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString(item.localPath);
    return data == null ? null : base64Decode(data);
  }

  static String contentTypeFor(String fileName) {
    switch (fileName.split('.').last.toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'mp4':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
        return 'audio/mp4';
      case 'wav':
        return 'audio/wav';
      case 'txt':
        return 'text/plain';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      default:
        return 'application/octet-stream';
    }
  }

  static String _uniqueName(String name) {
    final random = Random.secure();
    final suffix =
        '${DateTime.now().microsecondsSinceEpoch}_${random.nextInt(0xFFFFFFFF)}';
    return '${suffix}_${_safeName(name)}';
  }

  static String _safeName(String name) =>
      name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
}

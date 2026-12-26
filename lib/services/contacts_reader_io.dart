import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('colombe/contacts');

bool get canReadContacts => defaultTargetPlatform == TargetPlatform.android;

/// Les noms et numéros du répertoire, ou null si la personne refuse.
Future<List<(String, String)>?> readContacts() async {
  final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('read');
  if (rows == null) return null;
  return [for (final row in rows) ('${row['name']}', '${row['phone']}')];
}

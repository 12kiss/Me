import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('colombe/appareil');

bool get canReadPlace => defaultTargetPlatform == TargetPlatform.android;

Future<(double, double)?> readPlace() async {
  final found = await _channel.invokeMapMethod<String, double>('place');
  return found == null ? null : (found['lat']!, found['lng']!);
}

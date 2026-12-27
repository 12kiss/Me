import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_update_service.dart';

enum UpdateStep { idle, loading, waiting, paused, checking, ready, failed }

Future<String> _fingerprint(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();

/// Le téléchargement d'une mise à jour, unique pour toute l'application.
/// Il continue pendant qu'on écrit, reprend là où il s'était arrêté, et
/// n'est jamais installé sans que son empreinte soit la bonne.
class UpdateDownload extends ChangeNotifier {
  UpdateDownload({
    http.Client Function()? client,
    Future<Directory> Function()? folder,
    this.wait = const Duration(seconds: 2),
    this.stall = const Duration(seconds: 25),
    this.tries = 12,
  }) : _client = client ?? http.Client.new,
       _folder = folder ?? getTemporaryDirectory;

  static final instance = UpdateDownload();
  static const pendingKey = 'colombe_update_pending';

  final http.Client Function() _client;
  final Future<Directory> Function() _folder;
  final Duration wait, stall;
  final int tries;

  /// Vrai quand la mise à jour se fait toute seule : rien à l'écran.
  bool quiet = false;

  AppUpdateInfo? info;
  UpdateStep step = UpdateStep.idle;
  int received = 0;

  /// Octets par seconde, lissés pour que le temps restant ne saute pas.
  double speed = 0;
  File? file;
  http.Client? _open;
  Completer<void>? _pause;
  int _run = 0;

  int get total => info?.sizeBytes ?? 0;
  double get progress => total <= 0 ? 0 : (received / total).clamp(0.0, 1.0);
  bool get busy =>
      step == UpdateStep.loading ||
      step == UpdateStep.waiting ||
      step == UpdateStep.checking;

  Duration? get left => speed < 1024 || step != UpdateStep.loading
      ? null
      : Duration(seconds: ((total - received) / speed).ceil());

  void _set(UpdateStep value) {
    step = value;
    notifyListeners();
  }

  Future<File> _target(AppUpdateInfo of) async {
    final folder = await _folder();
    final name = 'COLOMBE-${of.sha256.substring(0, 16)}';
    // Les fichiers d'anciennes mises à jour prennent de la place pour rien.
    await for (final entry in folder.list()) {
      final base = entry.path.split(Platform.pathSeparator).last;
      if (entry is File &&
          RegExp(r'^COLOMBE-.*\.(apk|zip|part)$').hasMatch(base) &&
          !base.startsWith(name)) {
        try {
          await entry.delete();
        } catch (_) {
          // Le système le videra lui-même.
        }
      }
    }
    final kind = of.downloadUrl.path.endsWith('.zip') ? 'zip' : 'apk';
    return File('${folder.path}${Platform.pathSeparator}$name.$kind');
  }

  /// Ce qui est déjà dans l'appareil pour cette mise à jour.
  Future<void> prepare(AppUpdateInfo found) async {
    if (busy || info?.sha256 == found.sha256 && step != UpdateStep.failed) {
      return;
    }
    info = found;
    final target = await _target(found);
    final part = File('${target.path}.part');
    if (await target.exists()) {
      file = target;
      received = found.sizeBytes;
      _set(UpdateStep.ready);
    } else {
      received = await part.exists() ? await part.length() : 0;
      _set(received > 0 ? UpdateStep.paused : UpdateStep.idle);
    }
  }

  void show() {
    quiet = false;
    notifyListeners();
  }

  void pause() {
    if (step != UpdateStep.loading && step != UpdateStep.waiting) return;
    _run++;
    _open?.close();
    _pause?.complete();
    _pause = null;
    speed = 0;
    // Mise en pause exprès : on ne la repropose pas à chaque ouverture.
    unawaited(
      SharedPreferences.getInstance().then((prefs) => prefs.remove(pendingKey)),
    );
    _set(UpdateStep.paused);
  }

  Future<void> start(AppUpdateInfo found) async {
    if (busy) return;
    await prepare(found);
    if (step == UpdateStep.ready) return;
    final run = ++_run;
    _set(UpdateStep.loading);
    try {
      unawaited(
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setBool(pendingKey, true),
        ),
      );
      final target = await _target(found);
      final part = File('${target.path}.part');
      var failures = 0;
      while (true) {
        final before = await part.exists() ? await part.length() : 0;
        if (run != _run) return;
        if (before == found.sizeBytes) break;
        try {
          await _fetch(found, part, before, run);
          if (run != _run) return;
          if (received == found.sizeBytes) break;
          throw const HttpException('coupé');
        } catch (_) {
          if (run != _run) return;
          // Tant que ça avance, on ne se décourage pas.
          failures = received > before ? 1 : failures + 1;
          if (failures >= tries) rethrow;
          speed = 0;
          _set(UpdateStep.waiting);
          final pause = _pause = Completer<void>();
          await Future.any([
            pause.future,
            Future<void>.delayed(wait * failures.clamp(1, 8)),
          ]);
          if (run != _run) return;
          _set(UpdateStep.loading);
        }
      }
      received = found.sizeBytes;
      _set(UpdateStep.checking);
      // Hors du fil de l'écran : rien ne se fige pendant la vérification.
      final digest = await compute(_fingerprint, part.path);
      if (digest != found.sha256) {
        await part.delete();
        received = 0;
        throw const FormatException('La vérification de sécurité a échoué.');
      }
      file = await part.rename(target.path);
      _set(UpdateStep.ready);
    } catch (_) {
      if (run == _run) _set(UpdateStep.failed);
    }
  }

  Future<void> _fetch(AppUpdateInfo of, File part, int have, int run) async {
    final client = _open = _client();
    RandomAccessFile? out;
    try {
      final request = http.Request('GET', of.downloadUrl);
      if (have > 0) request.headers['Range'] = 'bytes=$have-';
      final reply = await client.send(request).timeout(stall);
      final range = reply.headers['content-range'] ?? '';
      final follows =
          reply.statusCode == 206 &&
          range.startsWith('bytes $have-') &&
          (range.endsWith('/${of.sizeBytes}') || range.endsWith('/*'));
      if (reply.statusCode != 200 && !follows) {
        // Un morceau qui ne correspond plus : on repart du début.
        if (have > 0 &&
            (reply.statusCode == 206 || reply.statusCode == 416) &&
            await part.exists()) {
          await part.delete();
        }
        throw HttpException('Réponse ${reply.statusCode}');
      }
      out = await part.open(
        mode: follows ? FileMode.writeOnlyAppend : FileMode.writeOnly,
      );
      received = follows ? have : 0;
      final watch = Stopwatch()..start();
      var shown = received;
      await for (final chunk in reply.stream.timeout(stall)) {
        if (run != _run) return;
        if (received + chunk.length > of.sizeBytes) {
          await out.truncate(0);
          received = 0;
          throw const FormatException('Fichier trop long.');
        }
        await out.writeFrom(chunk);
        received += chunk.length;
        // Quatre images par seconde suffisent pour une barre qui glisse.
        if (watch.elapsedMilliseconds >= 250) {
          final now =
              (received - shown) * 1000 / watch.elapsedMilliseconds.toDouble();
          speed = speed == 0 ? now : speed * .8 + now * .2;
          shown = received;
          watch.reset();
          notifyListeners();
        }
      }
    } finally {
      await out?.close();
      client.close();
    }
  }

  Future<void> install() async {
    final ready = file;
    if (ready == null || step != UpdateStep.ready) return;
    if (!await ready.exists()) {
      file = null;
      received = 0;
      _set(UpdateStep.idle);
      throw const FileSystemException('Fichier disparu');
    }
    if (Platform.isWindows) {
      await AppUpdateService.startWindowsUpdate(ready);
    } else {
      await AppUpdateService.openAndroidInstaller(ready);
    }
  }
}

/// « 12,4 Mo ».
String megas(num bytes) =>
    '${(bytes / 1048576).toStringAsFixed(bytes < 104857600 ? 1 : 0).replaceAll('.', ',')} Mo';

/// « encore 40 s », « encore 3 min ».
String leftText(Duration left) => left.inSeconds < 60
    ? 'encore ${left.inSeconds} s'
    : 'encore ${(left.inSeconds / 60).ceil()} min';

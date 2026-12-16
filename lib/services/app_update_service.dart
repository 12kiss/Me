import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.isUpdateAvailable,
    required this.downloadUrl,
    required this.sha256,
    required this.sizeBytes,
  });

  final String currentVersion;
  final String latestVersion;
  final bool isUpdateAvailable;
  final Uri downloadUrl;
  final String sha256;
  final int sizeBytes;
}

class AppUpdateService {
  static final Uri _siteRoot = Uri.parse('https://12kiss.github.io/Me/');
  static final Uri _manifestUrl =
      Uri.parse('https://12kiss.github.io/Me/downloads/manifest.json');

  static Future<AppUpdateInfo> checkForUpdates() async {
    final platform = Platform.isAndroid
        ? 'android'
        : Platform.isWindows
            ? 'windows'
            : throw UnsupportedError('COLOMBE met à jour Android et Windows.');

    final package = await PackageInfo.fromPlatform();
    final response = await http
        .get(_manifestUrl, headers: const {'Cache-Control': 'no-cache'})
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw HttpException('Le serveur de mise à jour ne répond pas.');
    }

    final manifest = jsonDecode(response.body) as Map<String, dynamic>;
    final version = manifest['version']?.toString();
    final downloads = manifest['downloads'];
    if (version == null || downloads is! Map) {
      throw const FormatException('Manifeste de mise à jour invalide.');
    }

    final release = downloads[platform];
    if (release is! Map || release['available'] != true) {
      throw const FormatException('Aucune version téléchargeable.');
    }

    final relativePath = release['path']?.toString() ?? '';
    final downloadUrl = _siteRoot.resolve(relativePath);
    if (downloadUrl.scheme != 'https' ||
        downloadUrl.host != _siteRoot.host ||
        !downloadUrl.path.startsWith(_siteRoot.path)) {
      throw const FormatException('Adresse de mise à jour non autorisée.');
    }

    final hash = release['sha256']?.toString().toLowerCase() ?? '';
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const FormatException('Empreinte de mise à jour invalide.');
    }
    final sizeBytes = int.tryParse(release['size_bytes']?.toString() ?? '') ?? 0;
    if (sizeBytes <= 0) {
      throw const FormatException('Taille de mise à jour invalide.');
    }

    return AppUpdateInfo(
      currentVersion: package.version,
      latestVersion: version,
      isUpdateAvailable: _compareVersions(version, package.version) > 0,
      downloadUrl: downloadUrl,
      sha256: hash,
      sizeBytes: sizeBytes,
    );
  }

  static int _compareVersions(String left, String right) {
    final a = left.split('+').first.split('.').map((part) => int.tryParse(part) ?? 0).toList();
    final b = right.split('+').first.split('.').map((part) => int.tryParse(part) ?? 0).toList();
    final length = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      final leftPart = i < a.length ? a[i] : 0;
      final rightPart = i < b.length ? b[i] : 0;
      if (leftPart != rightPart) return leftPart.compareTo(rightPart);
    }
    return 0;
  }

  static Future<File> downloadUpdate(
    AppUpdateInfo info, {
    void Function(int received, int total)? onProgress,
  }) async {
    final directory = await getTemporaryDirectory();
    final extension = Platform.isAndroid ? 'apk' : 'zip';
    final fileName = 'COLOMBE-' + info.latestVersion + '.' + extension;
    final file = File(directory.path + Platform.pathSeparator + fileName);
    final client = http.Client();
    final request = http.Request('GET', info.downloadUrl);
    try {
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 45));
      if (response.statusCode != 200) {
        throw HttpException('Le téléchargement a échoué (' + response.statusCode.toString() + ').');
      }

      final hashResults = AccumulatorSink<Digest>();
      final hashSink = sha256.startChunkedConversion(hashResults);
      final output = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.stream.timeout(const Duration(minutes: 5))) {
          output.add(chunk);
          hashSink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, info.sizeBytes);
        }
        await output.flush();
      } catch (_) {
        await output.close();
        hashSink.close();
        rethrow;
      }
      await output.close();
      hashSink.close();

      if (received != info.sizeBytes) {
        throw const FormatException('Le fichier téléchargé est incomplet.');
      }
      final digest = hashResults.events.single.toString();
      if (digest != info.sha256) {
        throw const FormatException('La vérification de sécurité a échoué.');
      }
      return file;
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    } finally {
      client.close();
    }
  }

  static Future<void> openAndroidInstaller(File apk) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Cette installation est réservée à Android.');
    }
    final result = await OpenFilex.open(apk.path);
    if (result.type != ResultType.done) {
      throw StateError(result.message);
    }
  }

  static Future<void> startWindowsUpdate(File archive) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('Cette installation est réservée à Windows.');
    }
    final executable = File(Platform.resolvedExecutable);
    final targetDirectory = executable.parent;
    if (!await executable.exists()) {
      throw const FileSystemException('Application Windows introuvable.');
    }

    final temporaryDirectory = await getTemporaryDirectory();
    final script = File(
      temporaryDirectory.path + Platform.pathSeparator + 'colombe-updater-' + pid.toString() + '.ps1',
    );
    const template = r'''param([switch]$Elevated)
$ErrorActionPreference = 'Stop'
$target = '__TARGET__'
$archive = '__ARCHIVE__'
$exe = '__EXE__'
$targetProcessId = __PID__

try {
  if (-not $Elevated) {
    try {
      $probe = Join-Path $target '.colombe-write-test-__PID__'
      [System.IO.File]::WriteAllText($probe, 'ok')
      Remove-Item -LiteralPath $probe -Force
    } catch {
      $elevatedArgs = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $PSCommandPath + '" -Elevated'
      Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $elevatedArgs
      exit
    }
  }

  Wait-Process -Id $targetProcessId -ErrorAction SilentlyContinue
  Expand-Archive -LiteralPath $archive -DestinationPath $target -Force
  Start-Process -FilePath $exe -WorkingDirectory $target
  Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
} catch {
  try {
    Add-Type -AssemblyName PresentationFramework
    [System.Windows.MessageBox]::Show(('La mise à jour de COLOMBE a échoué : ' + $_.Exception.Message), 'COLOMBE') | Out-Null
  } catch {}
}
''';
    final scriptContents = template
        .replaceAll('__TARGET__', targetDirectory.path.replaceAll("'", "''"))
        .replaceAll('__ARCHIVE__', archive.path.replaceAll("'", "''"))
        .replaceAll('__EXE__', executable.path.replaceAll("'", "''"))
        .replaceAll('__PID__', pid.toString());
    await script.writeAsString(scriptContents, flush: true);
    await Process.start(
      'powershell.exe',
      [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-File',
        script.path,
      ],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }
}

import 'dart:async';
import 'dart:io';

import 'package:colombe/services/app_update_service.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/services/update_download.dart';
import 'package:colombe/widgets/update_prompt.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _bytes = List.generate(50000, (i) => (i * 31) % 251);

AppUpdateInfo _info({String? sha}) => AppUpdateInfo(
  currentVersion: '0.1.0',
  latestVersion: '0.1.0',
  isUpdateAvailable: true,
  downloadUrl: Uri.parse('https://colombeapp.com/downloads/a.apk'),
  sha256: sha ?? sha256.convert(_bytes).toString(),
  sizeBytes: _bytes.length,
);

/// Un serveur qui coupe après [cut] octets, tant que [cuts] n'est pas épuisé.
class _Server {
  _Server({this.cuts = 0, this.cut = 20000, this.ranges = true});
  int cuts;
  final int cut;
  final bool ranges;
  final asked = <String?>[];

  http.Client client() => MockClient.streaming((request, _) async {
    final range = request.headers['Range'];
    asked.add(range);
    final from = ranges && range != null
        ? int.parse(range.substring(6, range.length - 1))
        : 0;
    final broken = cuts-- > 0;
    Stream<List<int>> body() async* {
      final end = broken ? (from + cut).clamp(0, _bytes.length) : _bytes.length;
      for (var i = from; i < end; i += 5000) {
        yield _bytes.sublist(i, (i + 5000).clamp(0, end));
      }
      if (broken) throw const SocketException('coupé');
    }

    return http.StreamedResponse(
      body(),
      from > 0 ? 206 : 200,
      headers: {
        if (from > 0)
          'content-range': 'bytes $from-${_bytes.length - 1}/${_bytes.length}',
      },
    );
  });
}

void main() {
  late Directory folder;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    folder = Directory.systemTemp.createTempSync('colombe');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  UpdateDownload make(_Server server, {int tries = 12}) => UpdateDownload(
    client: server.client,
    folder: () async => folder,
    wait: const Duration(milliseconds: 1),
    tries: tries,
  );

  test('une coupure reprend au même endroit, sans rien perdre', () async {
    final server = _Server(cuts: 2);
    final d = make(server);
    File('${folder.path}/COLOMBE-ancien.apk').writeAsStringSync('vieux');
    await d.start(_info());
    expect(d.step, UpdateStep.ready);
    expect(server.asked, [null, 'bytes=20000-', 'bytes=40000-']);
    expect(d.file!.readAsBytesSync(), _bytes);
    expect(folder.listSync().length, 1);
    // Déjà téléchargée : rien n'est redemandé.
    final again = make(server);
    await again.start(_info());
    expect(again.step, UpdateStep.ready);
    expect(server.asked.length, 3);
  });

  test('un serveur sans reprise recommence proprement', () async {
    final server = _Server(cuts: 1, ranges: false);
    final d = make(server);
    await d.start(_info());
    expect(d.step, UpdateStep.ready);
    expect(d.file!.readAsBytesSync(), _bytes);
  });

  test('l’application fermée au milieu retrouve ses morceaux', () async {
    final first = make(_Server(cuts: 9, cut: 10000), tries: 1);
    await first.start(_info());
    expect(first.step, UpdateStep.failed);
    final server = _Server();
    final next = make(server);
    await next.prepare(_info());
    expect(next.step, UpdateStep.paused);
    expect(next.received, 10000);
    await next.start(_info());
    expect(server.asked, ['bytes=10000-']);
    expect(next.step, UpdateStep.ready);
  });

  test('un fichier différent n’est jamais prêt à installer', () async {
    final d = make(_Server());
    await d.start(_info(sha: 'a' * 64));
    expect(d.step, UpdateStep.failed);
    expect(d.file, isNull);
    expect(folder.listSync(), isEmpty);
  });

  test('le fichier du bon processeur est choisi', () {
    final all = {
      'android': {'path': 'tout', 'available': true},
      'android_arm64': {'path': '64', 'available': true},
      'android_arm': {'path': '32', 'available': false},
    };
    String path(String dart, [String platform = 'android']) =>
        (AppUpdateService.pick(all, platform, dart)! as Map)['path'].toString();
    expect(path('3.11 (stable) on "android_arm64"'), '64');
    expect(path('3.11 (stable) on "android_arm"'), 'tout');
    expect(path('3.11 (stable) on "android_x64"'), 'tout');
  });

  test('tailles et temps en mots simples', () {
    expect(megas(13002342), '12,4 Mo');
    expect(leftText(const Duration(seconds: 40)), 'encore 40 s');
    expect(leftText(const Duration(seconds: 130)), 'encore 3 min');
  });

  testWidgets('la ligne du haut et la feuille suivent le téléchargement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final d = make(_Server())
      ..info = _info()
      ..received = 25000
      ..speed = 4000
      ..step = UpdateStep.loading;
    await tester.pumpWidget(
      MaterialApp(
        theme: colombeTheme(),
        home: Scaffold(
          body: UpdateLine(
            download: d,
            child: UpdateSheet(info: _info(), download: d),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Mise à jour : 50 %'), findsOneWidget);
    expect(find.textContaining('encore 7 s'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(d.step, UpdateStep.paused);
    expect(find.text('Reprendre'), findsOneWidget);
    expect(find.text('Mise à jour : 50 %'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

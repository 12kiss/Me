import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:colombe/screens/photo_studio.dart';
import 'package:colombe/services/photo_edit.dart';
import 'package:colombe/services/report_pdf.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:colombe/widgets/school_photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// Un visage dessiné : jamais une vraie personne.
Uint8List _face({int width = 300, int height = 400}) {
  final picture = img.Image(width: width, height: height);
  img.fill(picture, color: img.ColorRgb8(150, 190, 220));
  img.fillCircle(
    picture,
    x: width ~/ 2,
    y: height * 2 ~/ 5,
    radius: width ~/ 4,
    color: img.ColorRgb8(120, 78, 52),
  );
  img.fillRect(
    picture,
    x1: width ~/ 5,
    y1: height * 3 ~/ 4,
    x2: width * 4 ~/ 5,
    y2: height,
    color: img.ColorRgb8(40, 70, 140),
  );
  return img.encodeJpg(picture);
}

List<double> _apply(Tones t, List<double> c) => [
  for (var r = 0; r < 3; r++)
    t[r * 5] * c[0] + t[r * 5 + 1] * c[1] + t[r * 5 + 2] * c[2] + t[r * 5 + 4],
];

void main() {
  test('les couleurs se combinent dans le bon ordre', () {
    expect(mixTones(plainTones, contrastTones(1.3)), contrastTones(1.3));
    final both = mixTones(gainTones(2, 1, 1), contrastTones(.5));
    final step = _apply(contrastTones(.5), [80, 50, 60]);
    for (final (i, value) in _apply(both, [40, 50, 60]).indexed) {
      expect(value, closeTo(step[i], .001));
    }
    final gray = _apply(PhotoFilter.all[9].tones, [200, 40, 90]);
    expect(gray[0], closeTo(gray[1], .01));
    expect(const PhotoEdit().tones, plainTones);
    expect(
      const PhotoEdit(filter: 5, strength: 0).tones,
      everyElement(isNotNull),
    );
    // Un gris moyen reste visible avec chaque filtre.
    for (final filter in PhotoFilter.all) {
      for (final value in _apply(filter.tones, [128, 128, 128])) {
        expect(value, inInclusiveRange(95, 175), reason: filter.name);
      }
    }
  });

  test('le cadre reste toujours dans la photo', () {
    const photo = Size(400, 300);
    for (final turns in [0, 1, 2, 3]) {
      for (final ratio in [null, 1.0, 9 / 16, 3 / 4]) {
        for (final center in const [Offset(-3, 9), Offset(.5, .5)]) {
          final edit = PhotoEdit(
            turns: turns,
            ratio: ratio,
            zoom: 2.5,
            center: center,
          );
          final whole = Offset.zero & edit.turned(photo);
          final part = edit.frame(photo);
          expect(whole.inflate(.01).contains(part.topLeft), isTrue);
          expect(whole.inflate(.01).contains(part.bottomRight), isTrue);
          if (ratio != null) {
            expect(part.width / part.height, closeTo(ratio, .001));
          }
        }
      }
    }
  });

  test('« Améliorer » ouvre une photo terne, sans toucher une bonne photo', () {
    Uint8List levels(int low, int high) => Uint8List.fromList([
      for (var i = 0; i < 400; i++) ...[
        for (var c = 0; c < 3; c++) low + (high - low) * i ~/ 399,
        255,
      ],
    ]);
    final dull = _apply(improveTones(levels(80, 140)), [80, 80, 80]);
    expect(dull[0], lessThan(79));
    expect(
      _apply(improveTones(levels(80, 140)), [140, 140, 140])[0],
      greaterThan(160),
    );
    final good = _apply(improveTones(levels(0, 255)), [128, 128, 128]);
    expect(good[0], closeTo(128, 4));
    expect(improveTones(Uint8List(0)), plainTones);
  });

  testWidgets('la photo finie a la bonne forme', (tester) async {
    await tester.runAsync(() async {
      final ui.Image photo = await openPhoto(_face(width: 400, height: 300));
      final done = img.decodeJpg(
        await renderPhoto(
          photo,
          const PhotoEdit(filter: 9, ratio: 1, turns: 1),
          side: 200,
        ),
      )!;
      expect((done.width, done.height), (200, 200));
      final middle = done.getPixel(100, 100);
      expect(middle.r - middle.b, lessThan(12));
      photo.dispose();
    });
  });

  testWidgets('un filtre se choisit et tout tient sur un petit écran', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: colombeTheme(),
        home: PhotoStudio(bytes: _face()),
      ),
    );
    for (var i = 0; i < 20 && find.text('Éclat').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await tester.tap(find.text('Éclat'));
    await tester.pump();
    expect(find.text('Force'), findsOneWidget);
    for (final tab in ['Réglages', 'Cadrer']) {
      await tester.tap(find.text(tab));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Carré'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final late in [false, true]) {
    testWidgets('la photo d’école est demandée (après sept jours : $late)', (
      tester,
    ) async {
      var asked = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: colombeTheme(),
          home: Scaffold(
            body: SchoolPhotoGate(
              school: 'Institut Exemple',
              onAdd: () => asked++,
              onLater: late ? null : () {},
            ),
          ),
        ),
      );
      expect(find.text('Plus tard'), late ? findsNothing : findsOneWidget);
      await tester.ensureVisible(find.text('Ajouter ma photo'));
      await tester.tap(find.text('Ajouter ma photo'));
      expect(asked, 1);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('le bulletin s’imprime avec la photo, et sans elle', () async {
    ReportSheet sheet(Uint8List? photo) => ReportSheet(
      school: 'Institut Exemple',
      student: 'Élève Exemple',
      klass: '6e A',
      term: '1er trimestre',
      summary: 'Points obtenus : 74 / 100 · Présences : 58',
      validated: '20/12/2026',
      signed: photo == null ? null : 'Parent Exemple, le 21/12/2026',
      photo: photo,
    );
    final full = await reportPdf(sheet(_face(width: 600, height: 800)));
    final empty = await reportPdf(sheet(null));
    expect(String.fromCharCodes(full.take(4)), '%PDF');
    expect(full.length, greaterThan(empty.length));
    final gray = img.decodeJpg(copyPhoto(_face())!)!.getPixel(150, 160);
    expect((gray.r - gray.g).abs(), lessThan(4));
    if (Platform.environment['CI'] == 'true') {
      File('build/bulletin.pdf')
        ..createSync(recursive: true)
        ..writeAsBytesSync(full);
    }
  });
}

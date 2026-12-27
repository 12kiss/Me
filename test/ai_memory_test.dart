import 'dart:math';
import 'dart:typed_data';

import 'package:colombe/services/ai_memory.dart';
import 'package:colombe/services/course.dart';
import 'package:colombe/services/shown_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('COLOMBE dit quand la discussion a eu lieu', () {
    final now = DateTime(2026, 12, 27, 0, 30);
    expect(sinceDay(DateTime(2026, 12, 27), now), 'aujourd’hui');
    expect(sinceDay(DateTime(2026, 12, 26, 23, 50), now), 'hier');
    expect(sinceDay(DateTime(2026, 12, 24, 8), now), 'il y a 3 jours');
    expect(sinceDay(DateTime(2026, 9, 20), now), 'il y a 3 mois');
  });

  test('une image montrée tient dans le message permis', () {
    expect(largestMessage('v=0\r\na=max-message-size:262144\r\n'), 256000);
    expect(largestMessage('a=max-message-size:100000'), 100000);
    expect(largestMessage('v=0'), 65536);
    final random = Random(1);
    const width = 900, height = 500;
    final pixels = Uint8List.fromList(
      List.generate(width * height * 4, (_) => random.nextInt(256)),
    );
    final jpeg = fitPixels((
      pixels: pixels,
      width: width,
      height: height,
      maxBytes: 48000,
    ));
    expect(jpeg.take(2), [0xFF, 0xD8]);
    expect(jpeg.length, lessThanOrEqualTo(48000));
    final item = showEvent('vu_1', jpeg, 'Voici')['item'] as Map;
    expect((item['content'] as List).last['type'], 'input_image');
  });

  test('un cours garde ses chapitres faits et ses leçons', () async {
    SharedPreferences.setMockInitialValues({});
    final course = Course.read('Droit', 'Université', {
      'title': 'Le contrat',
      'aim': 'Savoir lire un contrat.',
      'chapters': [
        {'title': 'Définition', 'goal': 'Définir un contrat.'},
        {'title': '', 'goal': 'vide'},
        {'title': 'Conditions', 'goal': 'Citer les conditions.'},
      ],
    });
    expect(course.chapters, hasLength(2));
    expect(course.next, 0);
    course.done.add(0);
    course.lessons[0] = {
      'title': 'Définition',
      'screens': [
        {'title': 'Un accord', 'text': 'Deux personnes.', 'items': []},
      ],
    };
    await course.keep('moi');
    await course.keep('moi');
    final saved = await Course.saved('moi');
    expect(saved, hasLength(1));
    expect(saved.single.next, 1);
    expect(saved.single.lesson(0)?.title, 'Définition');
    expect(saved.single.lesson(1), isNull);
    expect(await Course.saved('autre'), isEmpty);
    expect(() => Course.read('x', 'y', {}), throwsFormatException);
  });
}

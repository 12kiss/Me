import 'package:colombe/services/crash_service.dart';
import 'package:colombe/widgets/health_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    CrashService.forget();
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'COLOMBE',
      packageName: 'colombe',
      version: '0.1.0',
      buildNumber: '75',
      buildSignature: '',
    );
  });

  test('Internet coupé n’est pas une panne', () {
    expect(CrashService.matters('SocketException: Failed host lookup'), false);
    expect(CrashService.matters('AuthException(message: Invalid)'), false);
    expect(CrashService.matters('  '), false);
    expect(CrashService.matters('Null check operator used on a null'), true);
  });

  test(
    'une panne attend le compte, part une fois, et ne se répète pas',
    () async {
      final stack = StackTrace.fromString('#0 page.dart:12\n#1 main.dart:3');
      await CrashService.note('Null check operator', stack);
      await CrashService.note('Null check operator', stack);
      await CrashService.note('ClientException: coupé', stack);
      final sent = <Map<String, dynamic>>[];
      // Sans Internet, rien ne se perd.
      await CrashService.send(report: (_) async => throw Exception('coupé'));
      await CrashService.send(report: (crash) async => sent.add(crash));
      await CrashService.send(report: (crash) async => sent.add(crash));
      expect(sent, hasLength(1));
      expect(sent.single['p_message'], 'Null check operator');
      expect(sent.single['p_build'], '0.1.0+75');
      expect(sent.single['p_stack'], contains('page.dart:12'));
    },
  );

  test('cinq pannes par ouverture au plus', () async {
    for (var i = 0; i < 9; i++) {
      await CrashService.note('Panne $i', StackTrace.fromString('#0 a.dart'));
    }
    var sent = 0;
    await CrashService.send(report: (_) async => sent++);
    expect(sent, 5);
  });

  testWidgets('un morceau cassé reste lisible', (tester) async {
    await tester.pumpWidget(const BrokenPart());
    expect(find.textContaining('L’équipe COLOMBE sera prévenue'), findsOne);
  });

  testWidgets('la console montre la copie, les pannes et la clé', (
    tester,
  ) async {
    var solved = false, asked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HealthSection(
              load: () async => {
                'backup': {
                  'finished_at': DateTime.now().toUtc().toIso8601String(),
                  'tables': 139,
                  'rows': 1997,
                },
                'away': null,
                'key_seen': null,
                'crashes': [
                  {
                    'id': 4,
                    'message': 'Null check operator',
                    'stack': '#0 page.dart',
                    'builds': ['0.1.0+75'],
                    'devices': ['android'],
                    'times': 3,
                    'people': 2,
                    'last_at': '2026-12-29T10:00:00Z',
                    'solved_at': solved ? '2026-12-29T11:00:00Z' : null,
                  },
                ],
              },
              rescue: () async {
                asked++;
                return 'abcd' * 16;
              },
              solve: (id) async => solved = id == 4,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 pannes à réparer'), findsNothing);
    expect(find.text('Une panne à réparer'), findsOne);
    await tester.tap(find.text('Santé de COLOMBE'));
    await tester.pumpAndSettle();
    expect(find.textContaining('139 tables · 1997 lignes'), findsOne);
    expect(find.textContaining('Pas encore'), findsOne);

    await tester.tap(find.text('Clé de secours'));
    await tester.pumpAndSettle();
    expect(asked, 0);
    await tester.tap(find.text('Montrer la clé'));
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(find.textContaining('abcd abcd abcd'), findsOne);
    await tester.tap(find.text('C’est noté'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Réparé'));
    await tester.pumpAndSettle();
    expect(find.text('Tout va bien'), findsOne);
  });

  testWidgets('La place prise se voit, et avertit avant la limite', (
    tester,
  ) async {
    Map<String, Object> place(String key, int used, int allowed) => {
      'key': key,
      'used': used,
      'allowed': allowed,
      'peak': used,
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HealthSection(
              load: () async => {
                'backup': {
                  'finished_at': DateTime.now().toUtc().toIso8601String(),
                  'tables': 140,
                  'rows': 2000,
                },
                'crashes': const <Object>[],
                'capacity': [
                  place('online', 150, 200),
                  place('people', 1200, 50000),
                  place('base', 52000000, 500000000),
                  place('files', 0, 1000000000),
                ],
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bientôt plein'), findsOneWidget);
    await tester.tap(find.text('Santé de COLOMBE'));
    await tester.pumpAndSettle();
    expect(find.text('150 / 200'), findsOneWidget);
    expect(find.text('1 200 / 50 000'), findsOneWidget);
    expect(find.text('52 Mo / 500 Mo'), findsOneWidget);
    expect(find.text('Record : 150'), findsOneWidget);
  });
}

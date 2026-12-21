import 'package:colombe/widgets/school_overview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('school overview shows live values and opens a request', (
    tester,
  ) async {
    Map<String, dynamic>? reviewed;
    final now = DateTime.now().toIso8601String().substring(0, 10);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SchoolOverview(
              name: 'Institut',
              classes: const [
                {'id': 'class'},
              ],
              members: const [
                {'role': 'student'},
                {'role': 'teacher'},
              ],
              attendance: [
                <String, dynamic>{'day': now, 'status': 'present'},
                <String, dynamic>{'day': now, 'status': 'absent'},
              ],
              pending: const [
                {'user_id': 'user'},
              ],
              days: 7,
              onDaysChanged: (_) {},
              onReview: (r) => reviewed = r,
              nameFor: (_) => 'Amina',
            ),
          ),
        ),
      ),
    );
    expect(find.text('50 %'), findsOneWidget);
    await tester.ensureVisible(find.text('Amina'));
    await tester.tap(find.text('Amina'));
    expect(reviewed?['user_id'], 'user');
  });
}

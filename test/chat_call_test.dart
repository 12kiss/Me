import 'package:colombe/services/call_history.dart';
import 'package:colombe/widgets/chat_call.dart';
import 'package:colombe/ui.dart';
import 'package:flutter_test/flutter_test.dart';

CallEntry call(int minute, {String status = 'missed', String chat = 'a'}) => (
  conversation: chat,
  title: 'Amina',
  person: null,
  group: false,
  video: false,
  mine: false,
  status: status,
  fresh: false,
  at: DateTime.utc(2026, 12, 30, 7, minute),
);

Map<String, dynamic> message(int minute) => {
  'id': '$minute',
  'created_at': DateTime.utc(2026, 12, 30, 7, minute).toIso8601String(),
};

void main() {
  test('Les appels se rangent entre les messages, à leur heure', () {
    final rows = withCalls(
      [message(10), message(20)],
      [
        call(30),
        call(15),
        call(5),
        call(16, chat: 'b'),
        call(17, status: 'ringing'),
      ],
      'a',
    );
    expect(
      [for (final r in rows) DateTime.parse('${r['created_at']}').minute],
      [5, 10, 15, 20, 30],
    );
    // Il reste d'anciens messages : l'appel d'avant attend.
    expect(
      withCalls([message(10)], [call(5), call(15)], 'a', hasOlder: true),
      hasLength(2),
    );
    expect(withCalls([], [call(5)], 'a'), hasLength(1));
  });

  testWidgets('Un appel manqué se voit et se rappelle', (tester) async {
    var again = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ChatCall(call(5), onCall: () => again++)),
      ),
    );
    expect(find.text('Appel manqué'), findsOneWidget);
    await tester.tap(find.text('Rappeler'));
    expect(again, 1);
  });
}

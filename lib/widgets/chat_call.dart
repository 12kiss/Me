import '../services/call_history.dart';
import '../ui.dart';
import 'nuit.dart';

/// Range les appels de cette discussion entre les messages, à leur heure.
/// S'il reste d'anciens messages à charger, les appels plus vieux attendent.
List<Map<String, dynamic>> withCalls(
  List<Map<String, dynamic>> rows,
  List<CallEntry> calls,
  String conversation, {
  bool hasOlder = false,
}) {
  DateTime? at(Map<String, dynamic> m) =>
      DateTime.tryParse(m['created_at']?.toString() ?? '');
  final oldest = rows.isEmpty ? null : at(rows.first);
  final mine = [
    for (final call in calls)
      if (call.conversation == conversation &&
          call.status != 'ringing' &&
          !(hasOlder && (oldest == null || call.at.isBefore(oldest))))
        call,
  ]..sort((a, b) => a.at.compareTo(b.at));
  if (mine.isEmpty) return rows;
  final all = <Map<String, dynamic>>[];
  var next = 0;
  void add(CallEntry call) => all.add({
    'id': 'appel:${call.at.microsecondsSinceEpoch}',
    'created_at': call.at.toUtc().toIso8601String(),
    'call': call,
  });
  for (final row in rows) {
    final time = at(row);
    while (time != null && next < mine.length && mine[next].at.isBefore(time)) {
      add(mine[next++]);
    }
    all.add(row);
  }
  while (next < mine.length) {
    add(mine[next++]);
  }
  return all;
}

/// Un appel dans la discussion. Toucher pour rappeler.
class ChatCall extends StatelessWidget {
  const ChatCall(this.call, {super.key, required this.onCall});
  final CallEntry call;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final missed = !call.mine && call.status == 'missed';
    final color = missed ? Nuit.alerte : Nuit.vert;
    final word = call.mine
        ? (call.status == 'answered' ? 'Appel passé' : 'Sans réponse')
        : switch (call.status) {
            'missed' => 'Appel manqué',
            'refused' => 'Appel refusé',
            _ => 'Appel reçu',
          };
    final time = call.at.toLocal();
    String two(int n) => '$n'.padLeft(2, '0');
    return Align(
      alignment: call.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Material(
          color: Nuit.raised,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onCall,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 16, 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      call.video
                          ? (missed
                                ? Icons.missed_video_call_rounded
                                : Icons.videocam_rounded)
                          : missed
                          ? Icons.call_missed_rounded
                          : call.mine
                          ? Icons.call_made_rounded
                          : Icons.call_received_rounded,
                      size: 20,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        word,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: missed ? color : Nuit.text,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text.user(
                            '${two(time.hour)}:${two(time.minute)} · ',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Nuit.soft,
                            ),
                          ),
                          const Text(
                            'Rappeler',
                            style: TextStyle(fontSize: 12, color: Nuit.aqua),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

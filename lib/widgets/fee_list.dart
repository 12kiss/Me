import 'package:material_ui/material_ui.dart';

typedef FeeRow = Map<String, dynamic>;

double _number(Object? value) => double.tryParse(value?.toString() ?? '') ?? 0;

/// Montant lisible : « 50 USD » ou « 29,50 USD ».
String money(num amount, Object? currency) {
  final cents = (amount * 100).round();
  final text = cents % 100 == 0
      ? '${cents ~/ 100}'
      : (cents / 100).toStringAsFixed(2).replaceFirst('.', ',');
  return '$text $currency';
}

typedef FeeState = ({FeeRow fee, double paid, double left, bool late});

/// Ce qu'un élève doit encore, du plus urgent au plus lointain.
List<FeeState> feesOf(
  String student, {
  required List<FeeRow> fees,
  required List<FeeRow> payments,
  required List<FeeRow> enrollments,
  required DateTime now,
}) {
  final classes = {
    for (final e in enrollments)
      if (e['user_id'] == student) e['class_id'],
  };
  final today = DateTime(now.year, now.month, now.day);
  final result = <FeeState>[];
  for (final fee in fees) {
    if (fee['cancelled_at'] != null || classes.isEmpty) continue;
    if (fee['class_id'] != null && !classes.contains(fee['class_id'])) continue;
    var cents = 0;
    for (final p in payments) {
      if (p['fee_id'] == fee['id'] &&
          p['student_id'] == student &&
          p['cancelled_at'] == null) {
        cents += (_number(p['amount']) * 100).round();
      }
    }
    final left = (_number(fee['amount']) * 100).round() - cents;
    final due = DateTime.parse(fee['due_on'].toString());
    result.add((
      fee: fee,
      paid: cents / 100,
      left: left / 100,
      late: left > 0 && due.isBefore(today),
    ));
  }
  return result..sort((a, b) {
    if ((a.left > 0) != (b.left > 0)) return a.left > 0 ? -1 : 1;
    return a.fee['due_on'].toString().compareTo(b.fee['due_on'].toString());
  });
}

String feeDay(Object? value) {
  final d = DateTime.parse(value.toString());
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

class FeeList extends StatelessWidget {
  const FeeList({super.key, required this.states});
  final List<FeeState> states;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (states.isEmpty)
        const Card(child: ListTile(title: Text('Aucun frais demandé'))),
      for (final s in states)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: Icon(
              s.left <= 0
                  ? Icons.check_circle_outline
                  : Icons.payments_outlined,
              color: s.late ? Theme.of(context).colorScheme.error : null,
            ),
            title: Text(s.fee['title'].toString()),
            subtitle: Text(
              s.left <= 0
                  ? 'Payé · ${money(s.paid, s.fee['currency'])}'
                  : '${s.late ? 'En retard' : 'À payer'} · reste ${money(s.left, s.fee['currency'])} · avant le ${feeDay(s.fee['due_on'])}',
            ),
          ),
        ),
    ],
  );
}

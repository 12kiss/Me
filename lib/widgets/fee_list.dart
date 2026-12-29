import '../ui.dart';

import '../screens/payment_page.dart';
import '../screens/receipt_page.dart';
import 'nuit.dart';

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

typedef FeeState = ({
  FeeRow fee,
  double paid,
  double left,
  double discount,
  bool late,
  List<FeeRow> payments,
});

/// Ce qu'un élève doit encore, du plus urgent au plus lointain.
List<FeeState> feesOf(
  String student, {
  required List<FeeRow> fees,
  required List<FeeRow> payments,
  required List<FeeRow> enrollments,
  required DateTime now,
  List<FeeRow> discounts = const [],
  List<FeeRow> classRows = const [],
}) {
  final classes = {
    for (final e in enrollments)
      if (e['user_id'] == student) e['class_id'],
  };
  final years = {
    for (final c in classRows)
      if (classes.contains(c['id'])) c['year_id'],
  };
  final today = DateTime(now.year, now.month, now.day);
  final result = <FeeState>[];
  for (final fee in fees) {
    if (fee['cancelled_at'] != null || classes.isEmpty) continue;
    if (fee['class_id'] != null && !classes.contains(fee['class_id'])) continue;
    // Un frais de toute l'école vaut pour les classes de son année.
    if (fee['class_id'] == null &&
        fee['year_id'] != null &&
        classRows.isNotEmpty &&
        !years.contains(fee['year_id'])) {
      continue;
    }
    var cents = 0;
    final mine = <FeeRow>[];
    for (final p in payments) {
      if (p['fee_id'] == fee['id'] &&
          p['student_id'] == student &&
          p['cancelled_at'] == null) {
        cents += (_number(p['amount']) * 100).round();
        mine.add(p);
      }
    }
    final less = discounts
        .where((d) => d['fee_id'] == fee['id'] && d['student_id'] == student)
        .fold<int>(0, (n, d) => n + (_number(d['amount']) * 100).round());
    final left = (_number(fee['amount']) * 100).round() - less - cents;
    final due = DateTime.parse(fee['due_on'].toString());
    result.add((
      fee: fee,
      paid: cents / 100,
      left: left / 100,
      discount: less / 100,
      late: left > 0 && due.isBefore(today),
      payments: mine,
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
        const GlowRow(
          icon: Icons.verified_rounded,
          color: Nuit.vert,
          title: 'Aucun frais demandé',
        ),
      for (final s in states)
        GlowRow(
          icon: s.left <= 0 ? Icons.verified_rounded : Icons.payments_rounded,
          color: s.left <= 0
              ? Nuit.vert
              : s.late
              ? Nuit.rouge
              : Nuit.orange,
          title: s.fee['title'].toString(),
          subtitle: s.left <= 0
              ? 'Payé · ${money(s.paid, s.fee['currency'])}${s.discount > 0 ? ' · réduction ${money(s.discount, s.fee['currency'])}' : ''}'
              : '${s.late ? 'En retard' : 'À payer'} · reste ${money(s.left, s.fee['currency'])} · avant le ${feeDay(s.fee['due_on'])}${s.discount > 0 ? ' · réduction ${money(s.discount, s.fee['currency'])}' : ''}',
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  s.left <= 0 ? ReceiptPage(state: s) : PaymentPage(fee: s),
            ),
          ),
        ),
    ],
  );
}

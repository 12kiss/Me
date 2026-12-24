import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
import '../widgets/fee_list.dart';
import 'school_wizard_page.dart' show newSchoolId;

String feeError(Object error) {
  final text = error.toString();
  for (final entry in const {
    'payment_too_high': 'Ce montant dépasse ce qui reste à payer.',
    'payment_invalid': 'Vérifiez le montant et l’élève.',
    'fee_invalid': 'Vérifiez le nom, le montant et la date.',
    'fee_has_payments': 'Annulez d’abord les paiements de ce frais.',
    'Forbidden': 'La double vérification a expiré ou vous n’avez pas ce droit.',
  }.entries) {
    if (text.contains(entry.key)) return entry.value;
  }
  return 'Action impossible. Vérifiez la connexion et réessayez.';
}

/// Un frais, vu par la direction : qui a payé, combien, et l'enregistrement des paiements.
class FeePage extends StatefulWidget {
  const FeePage({
    super.key,
    required this.fee,
    required this.students,
    required this.enrollments,
  });
  final FeeRow fee;

  /// Identifiant de l'élève et son nom.
  final Map<String, String> students;
  final List<FeeRow> enrollments;

  @override
  State<FeePage> createState() => _FeePageState();
}

class _FeePageState extends State<FeePage> {
  List<FeeRow>? _payments;
  String? _error;

  /// Le même paiement renvoyé après une coupure garde son numéro.
  final _pending = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await supabase
          .from('school_fee_payments')
          .select()
          .eq('fee_id', widget.fee['id'].toString())
          .order('recorded_at');
      if (mounted) {
        setState(() {
          _payments = List<FeeRow>.from(rows);
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = feeError(error));
    }
  }

  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(feeError(error))));
      }
      return false;
    }
  }

  Future<void> _pay(String student, FeeState state) async {
    final result = await showDialog<({num amount, String method})>(
      context: context,
      builder: (_) => _PaymentDialog(
        name: widget.students[student] ?? 'Élève',
        left: state.left,
        currency: widget.fee['currency'].toString(),
      ),
    );
    if (result == null) return;
    final key = '$student ${result.amount} ${result.method}';
    final id = _pending.putIfAbsent(key, newSchoolId);
    final done = await _run(
      () => supabase.rpc(
        'colombe_record_fee_payment',
        params: {
          'p_id': id,
          'p_fee': widget.fee['id'],
          'p_student': student,
          'p_amount': result.amount,
          'p_method': result.method,
        },
      ),
    );
    if (done) _pending.remove(key);
  }

  Future<bool> _sure(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Garder'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Oui, annuler'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _cancelPayment(FeeRow payment) async {
    if (!await _sure(
      'Annuler ce paiement ?',
      'La famille sera prévenue. L’annulation reste dans le journal.',
    )) {
      return;
    }
    await _run(
      () => supabase.rpc(
        'colombe_cancel_fee_payment',
        params: {'p_id': payment['id']},
      ),
    );
  }

  Future<void> _cancelFee() async {
    if (!await _sure(
      'Annuler ce frais ?',
      'Les familles concernées seront prévenues.',
    )) {
      return;
    }
    final done = await _run(
      () => supabase.rpc(
        'colombe_cancel_fee',
        params: {'p_id': widget.fee['id']},
      ),
    );
    if (done && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final payments = _payments;
    final concerned =
        {
          for (final e in widget.enrollments)
            if (widget.fee['class_id'] == null ||
                e['class_id'] == widget.fee['class_id'])
              e['user_id'].toString(),
        }.toList()..sort(
          (a, b) =>
              (widget.students[a] ?? '').compareTo(widget.students[b] ?? ''),
        );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.fee['title'].toString()),
        actions: [
          IconButton(
            tooltip: 'Annuler ce frais',
            onPressed: _cancelFee,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: payments == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Text(_error!),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(
                  '${money(num.parse(widget.fee['amount'].toString()), widget.fee['currency'])} par élève · avant le ${feeDay(widget.fee['due_on'])}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const Text(
                  'COLOMBE note les paiements reçus par l’école. L’argent ne passe pas par l’application.',
                ),
                const SizedBox(height: 12),
                if (concerned.isEmpty) const Text('Aucun élève inscrit.'),
                for (final student in concerned)
                  Builder(
                    builder: (context) {
                      final state = feesOf(
                        student,
                        fees: [widget.fee],
                        payments: payments,
                        enrollments: widget.enrollments,
                        now: DateTime.now(),
                      ).single;
                      final mine = payments.where(
                        (p) => p['student_id'] == student,
                      );
                      return Card(
                        child: ExpansionTile(
                          title: Text(widget.students[student] ?? 'Élève'),
                          subtitle: Text(
                            state.left <= 0
                                ? 'Tout est payé'
                                : '${state.late ? 'En retard · ' : ''}reste ${money(state.left, widget.fee['currency'])}',
                          ),
                          children: [
                            for (final p in mine)
                              ListTile(
                                title: Text(
                                  '${money(num.parse(p['amount'].toString()), widget.fee['currency'])} · ${_methods[p['method']]}',
                                ),
                                subtitle: Text(
                                  '${feeDay(DateTime.parse(p['recorded_at'].toString()).toLocal())}${p['cancelled_at'] == null ? '' : ' · annulé'}',
                                ),
                                trailing: p['cancelled_at'] == null
                                    ? TextButton(
                                        onPressed: () => _cancelPayment(p),
                                        child: const Text('Annuler'),
                                      )
                                    : null,
                              ),
                            if (state.left > 0)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: FilledButton.icon(
                                  onPressed: () => _pay(student, state),
                                  icon: const Icon(Icons.add),
                                  label: const Text('Noter un paiement'),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
    );
  }
}

const _methods = {
  'cash': 'Espèces',
  'mobile': 'Mobile money',
  'bank': 'Banque',
  'other': 'Autre',
};

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({
    required this.name,
    required this.left,
    required this.currency,
  });
  final String name, currency;
  final double left;
  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _amount = TextEditingController();
  String _method = 'cash';
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = num.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (amount == null || amount <= 0 || amount > widget.left) {
      setState(
        () => _error = 'Entre 0 et ${money(widget.left, widget.currency)}',
      );
      return;
    }
    Navigator.pop(context, (amount: amount, method: _method));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Paiement de ${widget.name}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Montant reçu (${widget.currency})',
            helperText: 'Reste ${money(widget.left, widget.currency)}',
            errorText: _error,
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _method,
          decoration: const InputDecoration(labelText: 'Payé par'),
          items: [
            for (final m in _methods.entries)
              DropdownMenuItem(value: m.key, child: Text(m.value)),
          ],
          onChanged: (value) => _method = value ?? 'cash',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Retour'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Enregistrer')),
    ],
  );
}

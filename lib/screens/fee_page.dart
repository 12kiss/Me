import '../services/campus.dart';
import '../services/finance.dart';
import '../ui.dart';
import '../widgets/fee_list.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show newSchoolId;

export '../services/finance.dart' show feeError;

String _t(Object? value) => value?.toString() ?? '';
num _n(Object? value) => num.tryParse(_t(value)) ?? 0;

/// Un frais, vu par la caisse : qui a payé, combien, et ce qui reste.
class FeePage extends StatefulWidget {
  const FeePage({super.key, required this.fee, required this.finance});
  final FeeRow fee;
  final Finance finance;

  @override
  State<FeePage> createState() => _FeePageState();
}

class _FeePageState extends State<FeePage> with SchoolReads {
  Line _book = {};
  List<Line> _rows = [];
  String _query = '', _state = 'all';
  bool _more = false;

  /// Le même paiement renvoyé après une coupure garde son numéro.
  final _pending = <String, String>{};

  String get _fee => _t(widget.fee['id']);
  String get _currency => _t(widget.fee['currency']);

  Future<Line> _page(int offset) =>
      widget.finance.book(_fee, query: _query, state: _state, offset: offset);

  @override
  Future<void> read() async {
    // Relire garde toutes les pages déjà ouvertes.
    final wanted = _rows.length;
    final asked = (_query, _state);
    final book = await _page(0);
    final rows = List<Line>.from(book['rows'] as List);
    while (rows.length < wanted) {
      final next = List<Line>.from((await _page(rows.length))['rows'] as List);
      if (next.isEmpty) break;
      rows.addAll(next);
    }
    if (asked != (_query, _state)) return;
    _book = book;
    _rows = rows;
  }

  Future<void> _next() async {
    setState(() => _more = true);
    try {
      final next = await _page(_rows.length);
      _rows.addAll(List<Line>.from(next['rows'] as List));
    } catch (error) {
      _say(feeError(error));
    }
    if (mounted) setState(() => _more = false);
  }

  void _filter(VoidCallback change) {
    change();
    _rows = [];
    load();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
      await load();
      return true;
    } catch (error) {
      _say(feeError(error));
      return false;
    }
  }

  Future<void> _pay(Line row) async {
    final data = await schoolForm(context, 'Paiement de ${row['name']}', [
      SchoolField(
        'amount',
        'Montant reçu ($_currency)',
        kind: FieldKind.number,
        initial: _t(_n(row['left'])),
      ),
      const SchoolField(
        'method',
        'Payé par',
        options: payMethods,
        initial: 'cash',
      ),
    ]);
    if (data == null) return;
    final amount = _n(data['amount']);
    if (amount <= 0 || amount > _n(row['left'])) {
      return _say('Entre 0 et ${money(_n(row['left']), _currency)}');
    }
    final key = '${row['id']} $amount ${data['method']}';
    final id = _pending.putIfAbsent(key, newSchoolId);
    if (await _run(
      () =>
          widget.finance.pay(id, _fee, _t(row['id']), amount, data['method']!),
    )) {
      _pending.remove(key);
      _say('Paiement noté. La famille est prévenue.');
    }
  }

  Future<void> _discount(Line row) async {
    final data = await schoolForm(context, 'Réduction pour ${row['name']}', [
      SchoolField(
        'amount',
        'Montant retiré ($_currency), 0 = aucune',
        kind: FieldKind.number,
        initial: _t(_n(row['discount'])),
      ),
      SchoolField(
        'why',
        'Raison (la famille la lit)',
        optional: true,
        initial: _t(row['reason']),
      ),
    ]);
    if (data == null) return;
    await _run(
      () => widget.finance.discount(
        _fee,
        _t(row['id']),
        _n(data['amount']),
        data['why']!,
      ),
    );
  }

  Future<void> _cancelPayment(Line payment) async {
    if (!await sure(
      'Annuler ce paiement ?',
      'La famille sera prévenue. L’annulation reste dans le journal.',
      'Oui, annuler',
    )) {
      return;
    }
    await _run(() => widget.finance.cancelPayment(_t(payment['id'])));
  }

  Future<void> _cancelFee() async {
    if (!await sure(
      'Annuler ce frais ?',
      'Les familles concernées seront prévenues.',
      'Oui, annuler',
    )) {
      return;
    }
    if (await _run(() => widget.finance.cancelFee(_fee)) && mounted) {
      Navigator.pop(context);
    }
  }

  Widget _pupil(Line row) {
    final left = _n(row['left']), discount = _n(row['discount']);
    return GlowCard(
      child: ExpansionTile(
        shape: const Border(),
        title: Text.user(
          _t(row['name']),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            if (row['class'] != null) _t(row['class']),
            left <= 0
                ? 'Tout est payé'
                : '${row['late'] == true ? 'En retard · ' : ''}reste ${money(left, _currency)}',
            if (discount > 0) 'réduction ${money(discount, _currency)}',
          ].join(' · '),
          style: TextStyle(
            color: left <= 0
                ? Nuit.bon
                : row['late'] == true
                ? Nuit.alerte
                : Nuit.soft,
          ),
        ),
        children: [
          if (_t(row['reason']).isNotEmpty)
            ListTile(title: Text.user(_t(row['reason']))),
          for (final p in List<Line>.from(row['payments'] as List))
            ListTile(
              title: Text(
                '${money(_n(p['amount']), _currency)} · ${payMethods[p['method']]}',
              ),
              subtitle: Text(
                '${feeDay(DateTime.parse(_t(p['recorded_at'])).toLocal())}${p['cancelled_at'] == null ? '' : ' · annulé'}',
              ),
              trailing: p['cancelled_at'] == null
                  ? TextButton(
                      onPressed: () => _cancelPayment(p),
                      child: const Text('Annuler'),
                    )
                  : null,
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (left > 0)
                  FilledButton.icon(
                    onPressed: () => _pay(row),
                    icon: const Icon(Icons.add),
                    label: const Text('Noter un paiement'),
                  ),
                if (_book['admin'] == true)
                  OutlinedButton(
                    onPressed: () => _discount(row),
                    child: const Text('Réduction'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text.user(_t(widget.fee['title'])),
      actions: [
        IconButton(
          tooltip: tr('Annuler ce frais'),
          onPressed: _cancelFee,
          icon: const Icon(Icons.delete_outline_rounded),
        ),
      ],
    ),
    body: SpaceBody(
      child: state(() {
        final found = (_book['found'] as num?)?.toInt() ?? 0;
        final expected = _n(_book['expected']);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${money(_n(widget.fee['amount']), _currency)} par élève · avant le ${feeDay(widget.fee['due_on'])}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            GlowCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${money(_n(_book['paid']), _currency)} reçus',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: expected <= 0
                          ? 0
                          : (_n(_book['paid']) / expected)
                                .clamp(0, 1)
                                .toDouble(),
                      minHeight: 9,
                      color: Nuit.vert,
                      backgroundColor: Nuit.raised,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Reste ${money(_n(_book['left']), _currency)} · ${_book['pupils']} élève(s) · ${_book['late']} en retard',
                    style: const TextStyle(color: Nuit.soft),
                  ),
                ],
              ),
            ),
            const Text(
              'COLOMBE note les paiements reçus par l’école. L’argent ne passe pas par l’application.',
              style: TextStyle(color: Nuit.soft),
            ),
            const SizedBox(height: 10),
            TextField(
              decoration: InputDecoration(
                hintText: tr('Nom de l’élève'),
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onSubmitted: (v) => _filter(() => _query = v),
              onChanged: (v) {
                if (v.isEmpty || v.length > 1) _filter(() => _query = v);
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final (key, label) in const [
                  ('all', 'Tous'),
                  ('left', 'À payer'),
                  ('paid', 'Payés'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _state == key,
                    onSelected: (_) => _filter(() => _state = key),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (_rows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('Aucun élève ici.', textAlign: TextAlign.center),
              ),
            for (final row in _rows) _pupil(row),
            if (_rows.length < found)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton(
                  onPressed: _more ? null : _next,
                  child: Text('Voir la suite (${found - _rows.length})'),
                ),
              ),
          ],
        );
      }),
    ),
  );
}

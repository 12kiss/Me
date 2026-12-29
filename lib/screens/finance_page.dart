import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../services/campus.dart';
import '../services/finance.dart';
import '../services/registry.dart' show memberRoles;
import '../services/xlsx.dart';
import '../ui.dart';
import '../widgets/fee_list.dart' show feeDay, money;
import '../widgets/nuit.dart';
import '../widgets/school_choice.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show isoDay, newSchoolId;

String _t(Object? value) => value?.toString() ?? '';
num _n(Object? value) => num.tryParse(_t(value)) ?? 0;
const _strong = TextStyle(fontWeight: FontWeight.w800);

const _kinds = {
  'fee': ('Frais d’élève', Icons.school_rounded, Nuit.vert),
  'income': ('Autre entrée', Icons.south_west_rounded, Nuit.vert),
  'expense': ('Dépense', Icons.north_east_rounded, Nuit.orange),
  'salary': ('Salaire', Icons.badge_rounded, Nuit.violet),
};

/// La caisse de l'école : ce qui entre, ce qui sort, qui doit encore.
class FinancePage extends StatefulWidget {
  const FinancePage({
    super.key,
    required this.finance,
    this.classes = const [],
    this.year,
    this.now = DateTime.now,
  });
  final Finance finance;
  final List<Line> classes;

  /// L'année scolaire montrée : `{starts_on, ends_on}`.
  final Line? year;
  final DateTime Function() now;

  @override
  State<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends State<FinancePage> with SchoolReads {
  static const _all = 'tout';
  String _part = 'sum', _span = 'month', _class = _all;
  Line _data = {}, _late = {};
  List<Line> _lates = [], _staff = [];
  late DateTime _month = DateTime(widget.now().year, widget.now().month);
  bool _busy = false;

  bool get _admin => _data['admin'] == true;
  List<Line> _rows(String key) =>
      List<Line>.from((_data[key] as List?) ?? const []);

  (String, String) get _days {
    final now = widget.now();
    final today = isoDay(now);
    return switch (_span) {
      'day' => (today, today),
      'year' when widget.year != null => (
        _t(widget.year!['starts_on']),
        _t(widget.year!['ends_on']),
      ),
      'year' => (isoDay(DateTime(now.year)), today),
      _ => (isoDay(DateTime(now.year, now.month)), today),
    };
  }

  @override
  Future<void> read() async {
    final (from, to) = _days;
    _data = await widget.finance.overview(from, to);
    if (_part == 'late') {
      _late = await widget.finance.late(_class == _all ? null : _class, 0);
      _lates = List<Line>.from(_late['rows'] as List);
    }
    if (_part == 'pay' && _admin) {
      _staff = await widget.finance.salaries(isoDay(_month));
    }
  }

  void _pick(VoidCallback change) {
    setState(() {
      change();
      loading = true;
    });
    load();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _run(Future<void> Function() action, [String? done]) async {
    setState(() => _busy = true);
    var ok = true;
    try {
      await action();
      await load();
      if (done != null) _say(done);
    } catch (error) {
      ok = false;
      _say(feeError(error));
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  /// La devise la plus utilisée ici est proposée d'abord.
  String get _usual =>
      _t(_rows('currencies').firstOrNull?['currency'] ?? 'USD');

  Future<void> _add(String kind) async {
    final data = await schoolForm(
      context,
      kind == 'expense' ? 'Noter une dépense' : 'Noter une entrée',
      [
        SchoolField(
          'label',
          kind == 'expense' ? 'Pour quoi (ex. craies)' : 'De quoi (ex. don)',
        ),
        const SchoolField('amount', 'Montant', kind: FieldKind.number),
        SchoolField('currency', 'Devise', options: currencies, initial: _usual),
        const SchoolField(
          'method',
          'Payé par',
          options: payMethods,
          initial: 'cash',
        ),
        SchoolField(
          'day',
          'Date',
          kind: FieldKind.day,
          initial: isoDay(widget.now()),
        ),
      ],
    );
    if (data == null) return;
    await _run(
      () => widget.finance.saveCash({
        'p_id': newSchoolId(),
        'p_kind': kind,
        'p_label': data['label'],
        'p_amount': _n(data['amount']),
        'p_currency': data['currency'],
        'p_method': data['method'],
        'p_day': data['day'],
      }),
      kind == 'expense' ? 'Dépense notée.' : 'Entrée notée.',
    );
  }

  Future<void> _cancel(Line move) async {
    if (!await sure(
      'Annuler cette ligne ?',
      'Elle sort des comptes. L’annulation reste dans le journal.',
      'Oui, annuler',
    )) {
      return;
    }
    await _run(() => widget.finance.cancelCash(_t(move['id'])));
  }

  Future<void> _salary(Line person) async {
    final base = _n(person['amount']);
    final currency = _t(person['currency'] ?? _usual);
    final paid = _n((person['paid'] as Map)[currency]);
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text.user(_t(person['name'])),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'pay'),
            child: const Text('Noter un paiement'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'base'),
            child: const Text('Fixer le salaire du mois'),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    final data = await schoolForm(
      context,
      action == 'pay' ? 'Paiement de salaire' : 'Salaire du mois',
      [
        SchoolField(
          'amount',
          'Montant',
          kind: FieldKind.number,
          initial: action == 'base'
              ? (base > 0 ? _t(base) : '')
              : (base > paid ? _t(base - paid) : ''),
        ),
        SchoolField(
          'currency',
          'Devise',
          options: currencies,
          initial: currency,
        ),
        if (action == 'pay')
          const SchoolField(
            'method',
            'Payé par',
            options: payMethods,
            initial: 'cash',
          ),
      ],
    );
    if (data == null) return;
    await _run(
      () => action == 'base'
          ? widget.finance.setSalary(
              _t(person['id']),
              _n(data['amount']),
              data['currency']!,
            )
          : widget.finance.saveCash({
              'p_id': newSchoolId(),
              'p_kind': 'salary',
              'p_label': '',
              'p_amount': _n(data['amount']),
              'p_currency': data['currency'],
              'p_method': data['method'],
              'p_day': isoDay(widget.now()),
              'p_payee': person['id'],
              'p_period': isoDay(_month),
            }),
      action == 'base' ? 'Salaire enregistré.' : 'Paiement noté.',
    );
  }

  Future<void> _remind([Line? pupil]) async {
    if (pupil == null &&
        !await sure(
          'Envoyer un rappel à ces familles ?',
          'Chacune reçoit une notification avec le montant qui reste. Au plus une fois tous les trois jours.',
          'Envoyer',
        )) {
      return;
    }
    var sent = 0;
    if (await _run(() async {
      sent = await widget.finance.remind(
        klass: _class == _all ? null : _class,
        student: pupil == null ? null : _t(pupil['id']),
      );
    })) {
      _say(
        sent == 0
            ? 'Aucun rappel envoyé : déjà prévenue, ou sans compte.'
            : 'Rappel envoyé à $sent famille(s).',
      );
    }
  }

  Future<void> _export() async {
    final bytes = await compute(
      (List<List<Object?>> rows) {
        return xlsx('Caisse', rows);
      },
      [
        ['Date', 'Type', 'Détail', 'Entrée', 'Sortie', 'Devise', 'Payé par'],
        for (final m in _rows('moves'))
          [
            feeDay(m['day']),
            _kinds[m['kind']]!.$1,
            _t(m['label']),
            if (m['kind'] == 'fee' || m['kind'] == 'income')
              _n(m['amount'])
            else
              null,
            if (m['kind'] == 'expense' || m['kind'] == 'salary')
              _n(m['amount'])
            else
              null,
            _t(m['currency']),
            payMethods[m['method']],
          ],
      ],
    );
    await FilePicker.saveFile(
      fileName: 'caisse-COLOMBE.xlsx',
      bytes: bytes,
      mimeType: xlsxType,
    );
  }

  Widget _figure(String label, num amount, Object? currency, [Color? color]) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text.user(
              money(amount, currency),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );

  Widget _summary() {
    final list = _rows('currencies'), moves = _rows('moves');
    final count = (_data['count'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final (key, label) in const [
              ('day', 'Aujourd’hui'),
              ('month', 'Ce mois'),
              ('year', 'Cette année'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _span == key,
                onSelected: (_) => _pick(() => _span = key),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          const SchoolEmpty(
            Icons.account_balance_wallet_rounded,
            'Pas encore de comptes',
            'Créez un frais, ou notez une dépense.',
          ),
        for (final c in list)
          GlowCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Argent en caisse (espèces)',
                  style: TextStyle(color: Nuit.soft),
                ),
                Text.user(
                  money(_n(c['cash']), c['currency']),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Divider(height: 22),
                _figure('Frais reçus', _n(c['fees']), c['currency'], Nuit.bon),
                if (_n(c['income']) > 0)
                  _figure(
                    'Autres entrées',
                    _n(c['income']),
                    c['currency'],
                    Nuit.bon,
                  ),
                _figure('Dépenses', _n(c['expense']), c['currency']),
                _figure('Salaires', _n(c['salary']), c['currency']),
                const Divider(height: 22),
                _figure('Frais encore à payer', _n(c['left']), c['currency']),
                if (_n(c['late']) > 0)
                  _figure(
                    'Dont en retard (${c['late_pupils']} élève(s))',
                    _n(c['late']),
                    c['currency'],
                    Nuit.alerte,
                  ),
                if (_n(c['discount']) > 0)
                  _figure(
                    'Réductions accordées',
                    _n(c['discount']),
                    c['currency'],
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _add('expense'),
              icon: const Icon(Icons.north_east_rounded),
              label: const Text('Noter une dépense'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _add('income'),
              icon: const Icon(Icons.south_west_rounded),
              label: const Text('Noter une entrée'),
            ),
            if (moves.isNotEmpty)
              OutlinedButton.icon(
                onPressed: _export,
                icon: const Icon(Icons.table_view_rounded),
                label: const Text('Excel'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Mouvements', style: _strong),
        if (moves.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Rien sur cette période.',
              style: TextStyle(color: Nuit.soft),
            ),
          ),
        for (final m in moves)
          Builder(
            builder: (context) {
              final (name, icon, color) = _kinds[m['kind']]!;
              final out = m['kind'] == 'expense' || m['kind'] == 'salary';
              return GlowRow(
                icon: icon,
                color: color,
                title: _t(m['label']),
                subtitle:
                    '${tr(name)} · ${feeDay(m['day'])} · ${tr(payMethods[m['method']]!)}',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.user(
                      '${out ? '−' : '+'}${money(_n(m['amount']), m['currency'])}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: out ? Nuit.text : Nuit.bon,
                      ),
                    ),
                    if (m['can_cancel'] == true)
                      IconButton(
                        tooltip: tr('Annuler'),
                        onPressed: _busy ? null : () => _cancel(m),
                        icon: const Icon(Icons.close_rounded, color: Nuit.soft),
                      ),
                  ],
                ),
              );
            },
          ),
        if (count > moves.length)
          Text(
            '${moves.length} mouvements montrés sur $count. Choisissez une période plus courte.',
            style: const TextStyle(color: Nuit.soft),
          ),
      ],
    );
  }

  Widget _latePart() {
    final count = (_late['count'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.classes.length > 1)
          SchoolChoice(
            label: 'Classe',
            rows: [
              {'id': _all, 'name': tr('Toute l’école')},
              ...widget.classes,
            ],
            value: _class,
            onChanged: (v) => _pick(() => _class = v),
          ),
        if (count == 0)
          const SchoolEmpty(
            Icons.verified_rounded,
            'Aucun retard',
            'Toutes les dates de paiement sont respectées.',
          )
        else ...[
          Text('$count élève(s) en retard', style: _strong),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _remind,
            icon: const Icon(Icons.notifications_active_rounded),
            label: const Text('Rappeler toutes ces familles'),
          ),
          const SizedBox(height: 6),
        ],
        for (final p in _lates)
          GlowRow(
            icon: Icons.schedule_rounded,
            color: Nuit.rouge,
            title: _t(p['name']),
            subtitle: [
              if (p['class'] != null) _t(p['class']),
              for (final e in (p['owed'] as Map).entries)
                money(_n(e.value), e.key),
              '${tr('depuis le')} ${feeDay(p['since'])}',
              if (p['reached'] != true) tr('famille sans compte'),
              if (p['reminded'] != null)
                '${tr('rappel le')} ${feeDay(DateTime.parse(_t(p['reminded'])).toLocal())}',
            ].join(' · '),
            trailing: p['reached'] == true
                ? IconButton(
                    tooltip: tr('Rappeler'),
                    onPressed: _busy ? null : () => _remind(p),
                    icon: const Icon(Icons.notifications_active_outlined),
                  )
                : null,
          ),
        if (_lates.length < count)
          OutlinedButton(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      final next = await widget.finance.late(
                        _class == _all ? null : _class,
                        _lates.length,
                      );
                      _lates.addAll(List<Line>.from(next['rows'] as List));
                    } catch (error) {
                      _say(feeError(error));
                    }
                    if (mounted) setState(() => _busy = false);
                  },
            child: Text('Voir la suite (${count - _lates.length})'),
          ),
      ],
    );
  }

  Widget _payPart() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: tr('Mois précédent'),
            onPressed: () =>
                _pick(() => _month = DateTime(_month.year, _month.month - 1)),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text.user(
            '${_month.month.toString().padLeft(2, '0')} / ${_month.year}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          IconButton(
            tooltip: tr('Mois suivant'),
            onPressed: () =>
                _pick(() => _month = DateTime(_month.year, _month.month + 1)),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
      const Text(
        'Seules la direction et la personne concernée voient ces montants.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Nuit.soft),
      ),
      const SizedBox(height: 8),
      for (final p in _staff)
        Builder(
          builder: (context) {
            final base = _n(p['amount']), currency = p['currency'];
            final paid = p['paid'] as Map;
            final done = base > 0 && _n(paid[currency]) >= base;
            return GlowRow(
              icon: done ? Icons.verified_rounded : Icons.badge_rounded,
              color: done ? Nuit.vert : Nuit.violet,
              title: _t(p['name']),
              subtitle: [
                tr(memberRoles[p['role']] ?? ''),
                base > 0
                    ? '${tr('salaire')} ${money(base, currency)}'
                    : tr('salaire à fixer'),
                for (final e in paid.entries)
                  '${tr('payé')} ${money(_n(e.value), e.key)}',
              ].join(' · '),
              onTap: _busy ? null : () => _salary(p),
            );
          },
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Finances')),
    body: SpaceBody(
      child: state(
        () => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (key, label) in [
                  ('sum', 'Caisse'),
                  ('late', 'Retards'),
                  if (_admin) ('pay', 'Salaires'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _part == key,
                    onSelected: (_) => _pick(() => _part = key),
                  ),
              ],
            ),
            const Divider(height: 24),
            switch (_part) {
              'late' => _latePart(),
              'pay' => _payPart(),
              _ => _summary(),
            },
          ],
        ),
      ),
    ),
  );
}

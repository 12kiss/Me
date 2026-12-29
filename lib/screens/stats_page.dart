import '../services/campus.dart';
import '../services/finance.dart';
import '../ui.dart';
import '../widgets/fee_list.dart' show money;
import '../widgets/nuit.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';

num? _n(Object? value) => num.tryParse('$value');
String _percent(num? value) => value == null
    ? '—'
    : '${value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '').replaceFirst('.', ',')} %';

/// Une barre par ligne : le nom, la longueur, la valeur écrite.
class _Bars extends StatelessWidget {
  const _Bars(this.title, this.rows, {this.note});
  final String title;
  final String? note;
  final List<(String, num?, String)> rows;

  @override
  Widget build(BuildContext context) => GlowCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        if (note != null) Text(note!, style: const TextStyle(color: Nuit.soft)),
        const SizedBox(height: 8),
        for (final (name, value, label) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text.user(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text.user(
                        label,
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ((value ?? 0) / 100).clamp(0, 1).toDouble(),
                    minHeight: 8,
                    color: Nuit.bleu,
                    backgroundColor: Nuit.raised,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// L'école en chiffres : tout vient de la base, rien n'est estimé.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key, required this.finance});
  final Finance finance;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> with SchoolReads {
  Line _data = {};

  @override
  Future<void> read() async => _data = await widget.finance.stats();

  List<Line> _rows(String key) =>
      List<Line>.from((_data[key] as List?) ?? const []);

  Widget _tile(String label, Object? value, [String? more]) => GlowCard(
    margin: EdgeInsets.zero,
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text.user(
          '${value ?? '—'}',
          style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800),
        ),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (more != null)
          Text(
            more,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: Nuit.soft),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Statistiques')),
    body: SpaceBody(
      child: state(() {
        final pupils = Line.from((_data['pupils'] as Map?) ?? const {});
        final work = Line.from((_data['homework'] as Map?) ?? const {});
        final classes = _rows('classes'), weeks = _rows('weeks');
        final subjects = _rows('subjects'), fees = _rows('fees');
        final all = _n(pupils['all']) ?? 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_data['year'] != null)
              Text(
                'Année ${_data['year']}',
                style: const TextStyle(color: Nuit.soft),
              ),
            const SizedBox(height: 8),
            GlowGrid(
              height: 148,
              children: [
                _tile(
                  'Élèves',
                  pupils['all'],
                  '${pupils['girls']} filles · ${pupils['boys']} garçons',
                ),
                _tile('Personnel', _data['staff']),
                _tile(
                  'Avec un parent relié',
                  pupils['parents'],
                  all == 0
                      ? null
                      : _percent((_n(pupils['parents']) ?? 0) * 100 / all),
                ),
                _tile(
                  'Copies reçues',
                  work['copies'],
                  '${work['waiting']} à corriger',
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (weeks.isNotEmpty)
              _Bars('Présence, semaine après semaine', [
                for (final w in weeks)
                  () {
                    final d = DateTime.parse('${w['week']}');
                    return (
                      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}',
                      _n(w['presence']),
                      _percent(_n(w['presence'])),
                    );
                  }(),
              ], note: 'Les huit dernières semaines, retards compris.'),
            if (classes.any((c) => c['presence'] != null))
              _Bars('Présence par classe', [
                for (final c in classes)
                  (
                    '${c['name']}',
                    _n(c['presence']),
                    _percent(_n(c['presence'])),
                  ),
              ], note: 'Les trente derniers jours.'),
            if (classes.any((c) => c['average'] != null))
              _Bars('Moyenne par classe', [
                for (final c in classes)
                  (
                    '${c['name']}',
                    _n(c['average']),
                    '${_percent(_n(c['average']))} · ${_percent(_n(c['passed']))} ${tr('de réussite')}',
                  ),
              ], note: 'Bulletins publiés : ${_data['term']}'),
            if (subjects.isNotEmpty)
              _Bars('Moyenne par matière', [
                for (final s in subjects)
                  (
                    '${s['name']}',
                    _n(s['average']),
                    _percent(_n(s['average'])),
                  ),
              ], note: 'Bulletins publiés : ${_data['term']}'),
            for (final f in fees)
              _Bars('Frais payés en ${f['currency']}', [
                (
                  '${money(_n(f['paid']) ?? 0, f['currency'])} / ${money(_n(f['expected']) ?? 0, f['currency'])}',
                  (_n(f['expected']) ?? 0) == 0
                      ? 0
                      : _n(f['paid'])! * 100 / _n(f['expected'])!,
                  _percent(
                    (_n(f['expected']) ?? 0) == 0
                        ? null
                        : _n(f['paid'])! * 100 / _n(f['expected'])!,
                  ),
                ),
              ]),
            if (classes.isNotEmpty)
              _Bars('Élèves par classe', [
                for (final c in classes)
                  (
                    '${c['name']}',
                    all == 0 ? 0 : (_n(c['pupils']) ?? 0) * 100 / all,
                    '${c['pupils']} · ${c['girls']} ${tr('filles')}',
                  ),
              ]),
            if (weeks.isEmpty && subjects.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text(
                  'Les présences et les moyennes apparaissent après le premier appel et le premier bulletin publié.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Nuit.soft),
                ),
              ),
          ],
        );
      }),
    ),
  );
}

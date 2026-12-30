import '../ui.dart';

import '../services/campus.dart';
import '../services/grades.dart';
import '../widgets/nuit.dart';
import '../widgets/offline_note.dart';
import '../widgets/school_choice.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show isoDay, shownDay;

String _t(Object? value) => value?.toString() ?? '';

/// L'appel : tout le monde est présent, on touche seulement les autres.
class RollPage extends StatefulWidget {
  const RollPage({super.key, required this.grades});
  final Grades grades;

  @override
  State<RollPage> createState() => _RollPageState();
}

class _RollPageState extends State<RollPage> with SchoolReads {
  Line _desk = {}, _roll = {};
  String? _class, _day;
  final _marks = <String, String>{};
  bool _busy = false, _touched = false;

  List<Line> get _classes => namedClasses([
    for (final c in List<Line>.from((_desk['classes'] as List?) ?? const []))
      if (c['roll'] == true)
        {...c, if (c['called'] == true) 'name': '${c['name']} ✓'},
  ]);
  List<Line> get _pupils =>
      List<Line>.from((_roll['pupils'] as List?) ?? const []);
  bool get _taken => _roll['taken_at'] != null;

  @override
  Future<void> read() async {
    // Un appel commencé ne s'efface pas parce que l'école a bougé ailleurs.
    if (_touched) return;
    _desk = await widget.grades.desk();
    if (!_classes.any((c) => c['id'] == _class)) {
      _class = _classes.firstOrNull?['id'] as String?;
    }
    _day ??= _t(_desk['today']);
    _roll = _class == null ? {} : await widget.grades.roll(_class!, _day!);
    _marks
      ..clear()
      ..addAll({
        for (final p in _pupils) _t(p['id']): _t(p['status'] ?? 'present'),
      });
  }

  Future<void> _pick(VoidCallback change) async {
    if (_touched &&
        !await sure(
          'Laisser cet appel ?',
          'Il n’est pas enregistré.',
          'Laisser',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      change();
      _touched = false;
      loading = true;
    });
    await load();
  }

  Future<void> _choose() async {
    final now = DateTime.parse(_day!),
        last = DateTime.parse(_t(_desk['today']));
    final day = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: last.subtract(
        Duration(days: _desk['admin'] == true ? 365 : 14),
      ),
      lastDate: last,
    );
    if (day != null) await _pick(() => _day = isoDay(day));
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    _touched = false;
    final done = await act(
      () => widget.grades.saveRoll(_class!, _day!, [
        for (final e in _marks.entries) {'student': e.key, 'status': e.value},
      ], _label),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _touched = !done;
    });
    if (done) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(savedWords('Appel enregistré.'))));
    }
  }

  String get _label {
    final name = _t(
      _classes.where((c) => c['id'] == _class).firstOrNull?['name'],
    ).replaceAll(' ✓', '');
    return '${tr('Appel')} · $name · ${shownDay(DateTime.parse(_day!))}';
  }

  int _count(String status) => _marks.values.where((v) => v == status).length;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_touched,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final leave = await sure(
        'Laisser cet appel ?',
        'Il n’est pas enregistré.',
        'Laisser',
      );
      if (leave && context.mounted) {
        setState(() => _touched = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.pop(context);
        });
      }
    },
    child: Scaffold(
      appBar: AppBar(title: const GlowTitle('Faire l’appel')),
      bottomNavigationBar: loading || _pupils.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  sideRoom(context, most: 828),
                  8,
                  sideRoom(context, most: 828),
                  12,
                ),
                child: EnvolButton(
                  label: _taken
                      ? 'Enregistrer la correction'
                      : 'Enregistrer l’appel',
                  busy: _busy,
                  onPressed: _taken && !_touched ? null : _save,
                ),
              ),
            ),
      body: SpaceBody(
        child: state(() {
          if (_classes.isEmpty) {
            return const SchoolEmpty(
              Icons.fact_check_rounded,
              'Aucune classe',
              'La direction vous donne une classe dans « Affectations ».',
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const OfflineNote(),
              SchoolChoice(
                label: 'Classe',
                rows: _classes,
                value: _class,
                onChanged: (v) => _pick(() => _class = v),
              ),
              GlowRow(
                icon: Icons.event_rounded,
                color: Nuit.bleu,
                title: dayLabel(DateTime.parse(_day!)),
                subtitle: _roll['off'] != null
                    ? 'Congé : ${_roll['off']}'
                    : _roll['kept'] == true
                    ? 'Appel gardé sur cet appareil'
                    : _taken
                    ? 'Appel fait par ${_roll['taken_by']}'
                    : 'Appel pas encore fait',
                onTap: _choose,
              ),
              const SizedBox(height: 6),
              if (_pupils.isEmpty)
                const SchoolEmpty(
                  Icons.groups_rounded,
                  'Aucun élève dans cette classe',
                  'La direction inscrit d’abord les élèves.',
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    '${_count('present')} présents · ${_count('late')} en retard · ${_count('absent')} absents',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              for (final p in _pupils) _row(p),
            ],
          );
        }),
      ),
    ),
  );

  Widget _row(Line pupil) {
    final id = _t(pupil['id']), now = _marks[id];
    Widget choice(String value, String letter, String label, Color color) =>
        Semantics(
          button: true,
          selected: now == value,
          label: '${tr(label)} · ${pupil['name']}',
          excludeSemantics: true,
          child: InkResponse(
            key: ValueKey('$value $id'),
            radius: 28,
            onTap: () => setState(() {
              if (now == value) return;
              _marks[id] = value;
              _touched = true;
            }),
            child: Container(
              width: 44,
              height: 44,
              margin: const EdgeInsets.only(left: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: now == value ? color : Nuit.raised,
              ),
              child: Text(
                letter,
                style: TextStyle(
                  color: now == value ? Colors.white : Nuit.soft,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
            ),
          ),
        );
    return GlowCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.user(
                  _t(pupil['name']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (pupil['justified'] == true)
                  Text(
                    'Justifié : ${pupil['reason']}',
                    style: const TextStyle(color: Nuit.soft, fontSize: 13),
                  ),
              ],
            ),
          ),
          choice('present', 'P', 'Présent', Nuit.vert),
          choice('late', 'R', 'Retard', Nuit.orange),
          choice('absent', 'A', 'Absent', Nuit.rouge),
        ],
      ),
    );
  }
}

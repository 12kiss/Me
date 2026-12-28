import 'dart:async';
import 'dart:math' as math;

import '../config/supabase_config.dart';
import '../ui.dart';
import '../widgets/nuit.dart';

/// COLOMBE en direct : les vrais totaux, relus toutes les dix secondes.
class LivePage extends StatefulWidget {
  const LivePage({super.key, this.read});

  /// Pour les essais : les chiffres, sans serveur.
  final Future<Map<String, dynamic>> Function()? read;

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> with WidgetsBindingObserver {
  Map<String, dynamic>? _data;
  Timer? _timer;
  bool _lost = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) {
        unawaited(_load());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = widget.read != null
          ? await widget.read!()
          : Map<String, dynamic>.from(
              await supabase.rpc('colombe_public_stats') as Map,
            );
      if (mounted) {
        setState(() {
          _data = data;
          _lost = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _lost = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('COLOMBE en direct', size: 22)),
    body: _data == null
        ? Center(
            child: _lost
                ? TextButton(
                    onPressed: _load,
                    child: const Text('Pas de réseau. Réessayer'),
                  )
                : const CircularProgressIndicator(),
          )
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 30),
                children: [LiveNumbers(_data!, lost: _lost)],
              ),
            ),
          ),
  );
}

class LiveNumbers extends StatelessWidget {
  const LiveNumbers(this.data, {super.key, this.lost = false});
  final Map<String, dynamic> data;
  final bool lost;

  int _n(String key) => (data[key] as num? ?? 0).toInt();

  Widget _count(int value, double size, {Color? color}) =>
      TweenAnimationBuilder(
        tween: Tween(end: value.toDouble()),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, shown, _) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.user(
            spaced(shown.round()),
            style: TextStyle(
              fontSize: size,
              height: 1.05,
              color: color,
              fontWeight: FontWeight.w900,
              letterSpacing: -1,
            ),
          ),
        ),
      );

  /// 1250000 devient « 1 250 000 ».
  static String spaced(int value) => '$value'.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]}\u202F',
  );

  static String flag(String code) => code.length != 2
      ? '🌍'
      : String.fromCharCodes([
          for (final unit in code.toUpperCase().codeUnits) unit + 127397,
        ]);

  @override
  Widget build(BuildContext context) {
    final countries = [
      for (final row in data['by_country'] as List? ?? const [])
        Map<String, dynamic>.from(row as Map),
    ];
    final most = countries.fold<num>(
      1,
      (top, row) => math.max(top, row['n'] as num),
    );
    final growth = [
      for (final row in data['growth'] as List? ?? const [])
        ((row as Map)['n'] as num).toDouble(),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 0),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: Nuit.carte,
            borderRadius: BorderRadius.circular(28),
          ),
          child: OnColor(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.circle,
                      size: 11,
                      color: lost
                          ? const Color(0xFFFFD48A)
                          : const Color(0xFF7CF0C5),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        lost ? 'Réseau coupé, je réessaie' : 'En direct',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _count(_n('accounts'), 64),
                const Text('personnes sur COLOMBE'),
                const SizedBox(height: 8),
                Text(
                  '${spaced(_n('online'))} en ligne maintenant, ${spaced(_n('today'))} en 24 heures',
                ),
                SizedBox(
                  height: 96,
                  width: double.infinity,
                  child: CustomPaint(painter: _Growth(growth)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: MediaQuery.textScalerOf(context).scale(60) + 92,
          ),
          children: [
            for (final (icon, color, name, value) in [
              (Icons.backpack_rounded, Nuit.orange, 'Élèves', _n('pupils')),
              (Icons.school_rounded, Nuit.violet, 'Étudiants', _n('students')),
              (
                Icons.co_present_rounded,
                Nuit.vert,
                'Professeurs',
                _n('teachers'),
              ),
              (
                Icons.family_restroom_rounded,
                Nuit.rose,
                'Parents',
                _n('parents'),
              ),
              (Icons.apartment_rounded, Nuit.bleu, 'Écoles', _n('schools')),
              (Icons.public_rounded, Nuit.cyan, 'Pays', _n('countries')),
            ])
              GlowCard(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GlowIcon(icon, color: color, size: 34),
                      const Spacer(),
                      SizedBox(height: 34, child: _count(value, 30)),
                      Text(
                        name,
                        style: const TextStyle(color: Nuit.soft, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 22),
        const GlowTitle('Les pays', size: 20),
        const SizedBox(height: 8),
        if (countries.isEmpty)
          const Text(
            'Personne n’a encore indiqué son pays.',
            style: TextStyle(color: Nuit.soft),
          ),
        for (final (i, row) in countries.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Text.user(
                  flag('${row['code']}'),
                  style: const TextStyle(fontSize: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.user(
                        '${row['name']}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: TweenAnimationBuilder(
                          tween: Tween(end: (row['n'] as num) / most),
                          duration: const Duration(milliseconds: 900),
                          builder: (_, part, _) => LinearProgressIndicator(
                            value: part.toDouble(),
                            minHeight: 8,
                            color: Nuit.at(i),
                            backgroundColor: Nuit.line,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Text.user(
                  spaced((row['n'] as num).toInt()),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        const Text(
          'De vrais totaux, relus toutes les dix secondes. Aucun nom et aucune école ne sont montrés.',
          style: TextStyle(color: Nuit.soft, fontSize: 12.5),
        ),
      ],
    );
  }
}

/// Les comptes des trente derniers jours.
class _Growth extends CustomPainter {
  const _Growth(this.values);
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final top = math.max(1.0, values.reduce(math.max));
    Offset at(int i) => Offset(
      size.width * i / (values.length - 1),
      size.height * (1 - .78 * values[i] / top) - 3,
    );
    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      final a = at(i - 1), b = at(i), middle = (a.dx + b.dx) / 2;
      line.cubicTo(middle, a.dy, middle, b.dy, b.dx, b.dy);
    }
    final area = Path.from(line)
      ..lineTo(size.width + 30, at(values.length - 1).dy)
      ..lineTo(size.width + 30, size.height)
      ..lineTo(-30, size.height)
      ..lineTo(-30, at(0).dy)
      ..close();
    canvas
      ..drawPath(
        area,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x66FFFFFF), Color(0x00FFFFFF)],
          ).createShader(Offset.zero & size),
      )
      ..drawPath(
        line,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_Growth old) => old.values != values;
}

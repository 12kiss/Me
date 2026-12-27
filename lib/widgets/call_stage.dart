import 'dart:async';
import 'dart:math' as math;

import '../ui.dart';

import 'colombe_avatar.dart';

/// Où en est l'appel, vraiment.
enum CallPhase {
  prepare,
  calling,
  ringing,
  connecting,
  connected,
  weak,
  refused,
  busy,
  noAnswer,
  failed,
  over;

  /// L'appel est fini, bien ou mal.
  bool get done => index >= refused.index;

  /// Il vaut la peine de proposer « Rappeler ».
  bool get again => done && this != over;

  /// Envoyé, ça sonne, connecté.
  int get step => switch (this) {
    prepare => 0,
    calling => 1,
    ringing => 2,
    _ => 3,
  };

  String get words => switch (this) {
    prepare => 'Préparation de l’appel…',
    calling => 'On cherche son téléphone…',
    ringing => 'Ça sonne…',
    connecting => 'On vous relie…',
    connected => 'Connecté',
    weak => 'Réseau faible, on se reconnecte…',
    refused => 'Appel refusé',
    busy => 'Déjà en ligne avec quelqu’un',
    noAnswer => 'Pas de réponse',
    failed => 'L’appel ne passe pas',
    over => 'Appel terminé',
  };
}

String callClock(Duration time) {
  String two(int n) => n.toString().padLeft(2, '0');
  final minutes = '${two(time.inMinutes % 60)}:${two(time.inSeconds % 60)}';
  return time.inHours > 0 ? '${time.inHours}:$minutes' : minutes;
}

/// Le temps passé ensemble, qui avance seul.
class CallTimer extends StatefulWidget {
  const CallTimer(this.since, {super.key, this.style});
  final DateTime since;
  final TextStyle? style;

  @override
  State<CallTimer> createState() => _CallTimerState();
}

class _CallTimerState extends State<CallTimer> {
  late final _tick = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    callClock(DateTime.now().difference(widget.since)),
    style: widget.style,
  );
}

/// Le décor d'un appel : un bleu profond qui va vers le violet, des étoiles,
/// ce qu'on regarde au milieu et les boutons dans un panneau en bas.
class CallStage extends StatelessWidget {
  const CallStage({
    super.key,
    required this.body,
    required this.panel,
    this.behind,
    this.top,
  });
  final Widget body, panel;

  /// L'image de l'autre personne, sur tout l'écran.
  final Widget? behind;
  final Widget? top;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF16224F),
    body: Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF5546D6), Color(0xFF2A5FD0), Color(0xFF0B7391)],
              stops: [0, .55, 1],
            ),
          ),
        ),
        const RepaintBoundary(
          child: CustomPaint(painter: _Stars(), size: Size.infinite),
        ),
        ?behind,
        SafeArea(
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Colors.white),
            child: Column(
              children: [
                ?top,
                Expanded(child: body),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                  child: panel,
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _Stars extends CustomPainter {
  const _Stars();

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(12);
    final dot = Paint();
    for (var i = 0; i < 54; i++) {
      final y = random.nextDouble();
      dot.color = Colors.white.withValues(
        alpha: (.12 + random.nextDouble() * .4) * (1 - y * .7),
      );
      canvas.drawCircle(
        Offset(random.nextDouble() * size.width, y * size.height * .75),
        .8 + random.nextDouble() * 1.6,
        dot,
      );
    }
  }

  @override
  bool shouldRepaint(_Stars oldDelegate) => false;
}

/// La photo, avec des ondes tant que l'appel cherche ou sonne.
class CallFace extends StatefulWidget {
  const CallFace({
    super.key,
    required this.name,
    this.photoUrl,
    this.design,
    this.group = false,
    this.radius = 84,
    this.waves = false,
  });
  final String name;
  final String? photoUrl;
  final int? design;
  final bool group, waves;
  final double radius;

  @override
  State<CallFace> createState() => _CallFaceState();
}

class _CallFaceState extends State<CallFace>
    with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  void _follow() {
    if (widget.waves && !MediaQuery.disableAnimationsOf(context)) {
      if (!_wave.isAnimating) _wave.repeat();
    } else {
      _wave.stop();
      _wave.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(CallFace old) {
    super.didUpdateWidget(old);
    _follow();
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: widget.radius * 3,
      child: CustomPaint(
        painter: _Waves(_wave, widget.radius),
        child: Center(
          child: ColombeAvatar(
            name: widget.name,
            photoUrl: widget.photoUrl,
            design: widget.design,
            group: widget.group,
            radius: widget.radius,
          ),
        ),
      ),
    ),
  );
}

class _Waves extends CustomPainter {
  _Waves(this.time, this.radius) : super(repaint: time);
  final Animation<double> time;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (time.value == 0) {
      for (final (extra, alpha) in const [(1.24, .12), (1.11, .16)]) {
        canvas.drawCircle(
          center,
          radius * extra,
          Paint()..color = Colors.white.withValues(alpha: alpha),
        );
      }
      return;
    }
    for (var i = 0; i < 3; i++) {
      final t = (time.value + i / 3) % 1;
      canvas.drawCircle(
        center,
        radius * (1 + .5 * Curves.easeOut.transform(t)),
        Paint()..color = Colors.white.withValues(alpha: .24 * (1 - t)),
      );
    }
  }

  @override
  bool shouldRepaint(_Waves oldDelegate) => oldDelegate.radius != radius;
}

/// Envoyé, ça sonne, connecté : on voit jusqu'où l'appel est arrivé.
class CallSteps extends StatelessWidget {
  const CallSteps(this.step, {super.key});
  final int step;

  static const _names = ['Envoyé', 'Ça sonne', 'Connecté'];

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr(
      step == 0
          ? 'Appel pas encore envoyé'
          : 'Étape $step sur 3 : ${_names[step - 1]}',
    ),
    child: ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0x3308102E),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, name) in _names.indexed) ...[
              if (i > 0)
                Container(
                  width: 14,
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: Colors.white.withValues(alpha: step > i ? .9 : .3),
                ),
              Icon(
                step > i
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 15,
                color: Colors.white.withValues(alpha: step > i ? 1 : .55),
              ),
              const SizedBox(width: 4),
              Text.user(
                name,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: step == i + 1 ? FontWeight.w800 : FontWeight.w500,
                  color: Colors.white.withValues(alpha: step > i ? 1 : .75),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Un bouton rond et son mot. Sans action, il est grisé.
class CallButton {
  const CallButton(
    this.icon,
    this.label,
    this.onPressed, {
    this.on = false,
    this.color,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// Allumé : fond blanc, dessin bleu.
  final bool on;
  final Color? color;

  static const red = Color(0xFFE5243B);
  static const green = Color(0xFF14915B);
}

class CallPanel extends StatelessWidget {
  const CallPanel(this.buttons, {super.key, this.compact = false});
  final List<CallButton> buttons;

  /// Une seule ligne sans mots, pour laisser la place à l'image.
  final bool compact;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth > 620;
      final small = compact || wide;
      final columns = small || buttons.length < 4 ? buttons.length : 3;
      final width = math.min(
        box.maxWidth,
        small ? buttons.length * 104.0 + 24 : 460.0,
      );
      // Les bords et l'arrondi comptent : sinon le dernier bouton descend.
      final cell = ((width - 28) / columns).floorToDouble();
      return Container(
        width: width,
        padding: EdgeInsets.fromLTRB(12, small ? 14 : 22, 12, small ? 12 : 18),
        decoration: BoxDecoration(
          color: const Color(0xC70B1230),
          borderRadius: BorderRadius.circular(small ? 32 : 40),
          border: Border.all(color: const Color(0x2EFFFFFF)),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          runSpacing: 18,
          children: [
            for (final button in buttons)
              SizedBox(
                width: cell,
                child: _button(
                  button,
                  math.min(compact ? 50 : 66, cell - 6),
                  words: !compact,
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _button(CallButton b, double size, {required bool words}) {
    final off = b.onPressed == null;
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: tr(b.label),
            onPressed: b.onPressed,
            style: IconButton.styleFrom(
              fixedSize: Size.square(size),
              backgroundColor:
                  b.color ?? (b.on ? Colors.white : const Color(0x2BFFFFFF)),
              foregroundColor: b.on ? const Color(0xFF2A4FC0) : Colors.white,
              disabledBackgroundColor: const Color(0x14FFFFFF),
              disabledForegroundColor: const Color(0x66FFFFFF),
            ),
            icon: Icon(b.icon, size: size * .44),
          ),
          if (words) ...[
            const SizedBox(height: 7),
            Text(
              b.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: off ? const Color(0x99FFFFFF) : Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// La photo, le nom et ce qui se passe : le milieu d'un appel sans image.
class CallPerson extends StatelessWidget {
  const CallPerson({
    super.key,
    required this.name,
    required this.phase,
    this.words,
    this.hint,
    this.since,
    this.photoUrl,
    this.design,
    this.group = false,
    this.steps = false,
  });
  final String name;
  final CallPhase phase;
  final String? words, hint, photoUrl;
  final DateTime? since;
  final int? design;
  final bool group, steps;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final radius = (box.maxHeight * .17).clamp(34.0, 92.0);
      const style = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CallFace(
                name: name,
                photoUrl: photoUrl,
                design: design,
                group: group,
                radius: radius,
                waves: phase == CallPhase.calling || phase == CallPhase.ringing,
              ),
              Text.user(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 30,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: phase == CallPhase.connected && since != null
                    ? CallTimer(since!, style: style)
                    : Text(
                        words ?? phase.words,
                        textAlign: TextAlign.center,
                        style: style,
                      ),
              ),
              if (hint != null) ...[
                const SizedBox(height: 6),
                Text(
                  hint!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14.5,
                    height: 1.35,
                    color: Color(0xE6FFFFFF),
                  ),
                ),
              ],
              if (steps && !phase.done && phase.index < 4) ...[
                const SizedBox(height: 18),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: CallSteps(phase.step == 3 ? 2 : phase.step),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

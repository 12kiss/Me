import 'package:material_ui/material_ui.dart';

import '../widgets/nuit.dart';

typedef BoardStroke = ({Color color, double width, List<Offset> points});

/// Tableau blanc personnel. Il reste sur l'écran : rien n'est envoyé.
class WhiteboardPage extends StatefulWidget {
  const WhiteboardPage({super.key});

  @override
  State<WhiteboardPage> createState() => _WhiteboardPageState();
}

class _WhiteboardPageState extends State<WhiteboardPage> {
  static const _paper = Color(0xFFF8FAFF);
  static const _pens = [
    (Color(0xFF14142B), 'Noir'),
    (Nuit.bleu, 'Bleu'),
    (Nuit.rouge, 'Rouge'),
    (Nuit.vert, 'Vert'),
  ];
  final _strokes = <BoardStroke>[];
  Color _pen = _pens.first.$1;

  void _start(DragStartDetails d) => setState(
    () => _strokes.add((
      color: _pen,
      width: _pen == _paper ? 30 : 4,
      points: [d.localPosition],
    )),
  );

  Future<void> _clear() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Effacer le tableau ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Garder'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Effacer'),
          ),
        ],
      ),
    );
    if (sure == true && mounted) setState(_strokes.clear);
  }

  Widget _dot(Color color, String name, [IconData? icon]) => Semantics(
    selected: _pen == color,
    child: IconButton(
      tooltip: name,
      onPressed: () => setState(() => _pen = color),
      icon: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: _pen == color ? Nuit.cyan : const Color(0x66FFFFFF),
            width: _pen == color ? 4 : 1.5,
          ),
        ),
        child: icon == null ? null : Icon(icon, size: 18, color: Colors.black),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const GlowTitle('Tableau blanc'),
      actions: [
        IconButton(
          tooltip: 'Annuler le dernier trait',
          onPressed: _strokes.isEmpty
              ? null
              : () => setState(_strokes.removeLast),
          icon: const Icon(Icons.undo_rounded),
        ),
        IconButton(
          tooltip: 'Tout effacer',
          onPressed: _strokes.isEmpty ? null : _clear,
          icon: const Icon(Icons.delete_sweep_rounded),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: GestureDetector(
                  key: const Key('tableau'),
                  onPanStart: _start,
                  onPanUpdate: (d) =>
                      setState(() => _strokes.last.points.add(d.localPosition)),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: BoardPainter(List.of(_strokes), _paper),
                  ),
                ),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (color, name) in _pens) _dot(color, name),
              _dot(_paper, 'Gomme', Icons.auto_fix_normal_rounded),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              'Ton tableau reste sur ton écran et s’efface en quittant.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Nuit.soft),
            ),
          ),
        ],
      ),
    ),
  );
}

class BoardPainter extends CustomPainter {
  const BoardPainter(this.strokes, this.paper);
  final List<BoardStroke> strokes;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = paper);
    for (final s in strokes) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = s.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (final p in s.points) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  // Le trait en cours change dans la même liste de points.
  @override
  bool shouldRepaint(BoardPainter old) => true;
}

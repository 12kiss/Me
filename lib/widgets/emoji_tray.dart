import 'dart:async';
import 'dart:math';

import '../ui.dart';

import '../services/emojis.dart';
import 'colombe_gif.dart';
import 'nuit.dart';

/// Choisir un emoji dans une feuille, pour réagir à un message.
Future<String?> pickEmoji(BuildContext context) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: EmojiTray(
        height: 420,
        onPick: (emoji) => Navigator.pop(context, emoji),
      ),
    ),
  ),
);

/// Tous les emojis à la place du clavier : récents, familles, recherche et peaux.
class EmojiTray extends StatefulWidget {
  const EmojiTray({
    super.key,
    required this.onPick,
    this.onErase,
    this.onGif,
    this.height = 300,
  });
  final ValueChanged<String> onPick;
  final VoidCallback? onErase;

  /// Null pour réagir à un message : seulement des emojis.
  final void Function(String code, String label)? onGif;
  final double height;

  @override
  State<EmojiTray> createState() => _EmojiTrayState();
}

class _EmojiTrayState extends State<EmojiTray> {
  static const _cell = 46.0, _head = 34.0;
  static const _icons = {
    'Récents': Icons.schedule_rounded,
    'Visages': Icons.emoji_emotions_outlined,
    'Personnes': Icons.waving_hand_outlined,
    'Animaux et nature': Icons.pets_rounded,
    'Nourriture': Icons.restaurant_rounded,
    'Voyages et lieux': Icons.directions_car_outlined,
    'Activités': Icons.sports_soccer_rounded,
    'Objets': Icons.lightbulb_outline_rounded,
    'Symboles': Icons.favorite_border_rounded,
    'Drapeaux': Icons.flag_outlined,
  };
  final _scroll = ScrollController();
  final _field = TextEditingController();
  List<EmojiGroup>? _groups = EmojiBook.ready;
  // Les récents ne bougent pas sous le doigt pendant qu'on choisit.
  late List<String> _recent = EmojiBook.recent;
  bool _searching = false;

  /// 0 : emojis, 1 : stickers, 2 : GIF de COLOMBE, 3 : GIF du monde.
  int _kind = 0;
  int _current = 0;

  /// Le début de chaque famille, recalculé avec la largeur.
  List<double> _starts = const [];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_moved);
    if (_groups == null) unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _field.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final found = await EmojiBook.load();
    if (mounted) {
      setState(() {
        _groups = found;
        _recent = EmojiBook.recent;
      });
    }
  }

  void _moved() {
    final at = _starts.lastIndexWhere((start) => start <= _scroll.offset + 1);
    if (at >= 0 && at != _current) setState(() => _current = at);
  }

  void _pick(String char) {
    unawaited(EmojiBook.used(char));
    widget.onPick(char);
  }

  Future<void> _skins(Emoji emoji) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Couleur de peau'),
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final (i, char) in [emoji.char, ...emoji.skins].indexed)
                IconButton(
                  tooltip: tr(
                    const [
                      'Jaune',
                      'Claire',
                      'Moyennement claire',
                      'Mate',
                      'Foncée',
                      'Très foncée',
                    ][i],
                  ),
                  isSelected: i == EmojiBook.tone,
                  onPressed: () => Navigator.pop(context, i),
                  icon: Text(char, style: const TextStyle(fontSize: 30)),
                ),
            ],
          ),
        ],
      ),
    );
    if (chosen == null) return;
    await EmojiBook.setTone(chosen);
    if (!mounted) return;
    setState(() {});
    _pick(EmojiBook.shown(emoji));
  }

  Widget _button(String char, {Emoji? emoji}) => Semantics(
    button: true,
    label: tr(emoji?.label ?? char),
    excludeSemantics: true,
    child: InkResponse(
      radius: 24,
      onTap: () => _pick(char),
      onLongPress: emoji == null || emoji.skins.isEmpty
          ? null
          : () => _skins(emoji),
      child: Center(
        child: Text(char, style: const TextStyle(fontSize: 27, height: 1.2)),
      ),
    ),
  );

  Widget _all(List<EmojiGroup> groups) => LayoutBuilder(
    builder: (context, box) {
      final columns = max(6, box.maxWidth ~/ _cell);
      final families = <(String, List<Widget Function()>)>[
        ('Récents', [for (final char in _recent) () => _button(char)]),
        for (final group in groups)
          (
            group.name,
            [
              for (final emoji in group.emojis)
                () => _button(EmojiBook.shown(emoji), emoji: emoji),
            ],
          ),
      ];
      // Une ligne à la fois : seules les lignes visibles sont dessinées.
      final lines = <(String?, List<Widget Function()>)>[];
      final starts = <double>[];
      var top = 0.0;
      for (final (name, cells) in families) {
        starts.add(top);
        lines.add((name, const []));
        top += _head;
        for (var i = 0; i < cells.length; i += columns) {
          lines.add((null, cells.sublist(i, min(i + columns, cells.length))));
          top += _cell;
        }
      }
      _starts = starts;
      return ListView.builder(
        controller: _scroll,
        padding: EdgeInsets.zero,
        itemCount: lines.length,
        itemExtentBuilder: (i, _) => i >= lines.length
            ? null
            : lines[i].$1 == null
            ? _cell
            : _head,
        itemBuilder: (context, i) {
          final (name, cells) = lines[i];
          return name != null
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Nuit.soft,
                    ),
                  ),
                )
              : Row(
                  children: [
                    for (var c = 0; c < columns; c++)
                      Expanded(
                        child: c < cells.length
                            ? cells[c]()
                            : const SizedBox.shrink(),
                      ),
                  ],
                );
        },
      );
    },
  );

  Widget _results() {
    final found = EmojiBook.find(_field.text);
    if (found.isEmpty) {
      return const Center(
        child: Text(
          'Aucun emoji. Essaie un autre mot.',
          style: TextStyle(color: Nuit.soft),
        ),
      );
    }
    return GridView.builder(
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 54,
        mainAxisExtent: _cell,
      ),
      itemCount: found.length,
      itemBuilder: (_, i) =>
          _button(EmojiBook.shown(found[i]), emoji: found[i]),
    );
  }

  Widget _kinds() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final (i, name) in const [
        'Emojis',
        'Stickers',
        'GIF COLOMBE',
        'GIF du monde',
      ].indexed)
        Flexible(
          child: TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: i == _kind ? Nuit.aqua : Nuit.soft,
            ),
            onPressed: () => setState(() {
              _kind = i;
              _searching = false;
              _current = 0;
            }),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _tabs(List<EmojiGroup> groups) {
    final names = ['Récents', for (final group in groups) group.name];
    return Row(
      children: [
        IconButton(
          tooltip: tr('Chercher un emoji'),
          onPressed: () => setState(() => _searching = true),
          icon: const Icon(Icons.search_rounded, size: 21),
        ),
        for (final (i, name) in names.indexed)
          Expanded(
            child: Tooltip(
              message: name,
              child: InkResponse(
                radius: 22,
                onTap: () {
                  if (_scroll.hasClients) {
                    _scroll.jumpTo(
                      min(_starts[i], _scroll.position.maxScrollExtent),
                    );
                    setState(() => _current = i);
                  }
                },
                child: SizedBox(
                  height: 44,
                  child: Icon(
                    _icons[name] ?? Icons.circle_outlined,
                    size: 20,
                    semanticLabel: tr(name),
                    color: i == _current ? Nuit.aqua : Nuit.soft,
                  ),
                ),
              ),
            ),
          ),
        if (widget.onErase != null)
          IconButton(
            tooltip: tr('Effacer'),
            onPressed: widget.onErase,
            icon: const Icon(Icons.backspace_outlined, size: 20),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final room = MediaQuery.sizeOf(context).height;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return SizedBox(
      // Avec le clavier ouvert pour chercher, on laisse voir la discussion.
      height: min(widget.height, room * (typing ? .28 : .45)),
      // Un fond uni : les dessins de la discussion gêneraient la lecture.
      child: Material(
        color: Nuit.panel,
        child: groups == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (widget.onGif != null && !typing) _kinds(),
                  if (_kind > 0)
                    Expanded(
                      child: GifGrid(
                        key: ValueKey(_kind),
                        stickers: _kind == 1,
                        world: _kind == 3,
                        onPick: widget.onGif!,
                      ),
                    )
                  else if (_searching)
                    TextField(
                      controller: _field,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: tr('Cœur, fête, Congo…'),
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: IconButton(
                          tooltip: tr('Fermer la recherche'),
                          onPressed: () => setState(() {
                            _searching = false;
                            _field.clear();
                            _current = 0;
                          }),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ),
                    )
                  else
                    _tabs(groups),
                  if (_kind == 0)
                    Expanded(
                      child: _searching && _field.text.trim().isNotEmpty
                          ? _results()
                          : _all(groups),
                    ),
                ],
              ),
      ),
    );
  }
}

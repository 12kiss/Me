import 'dart:async';

import '../config/supabase_config.dart';
import '../services/campus.dart';
import '../services/workshop.dart';
import '../utils/ui_helpers.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';
import 'school_wizard_page.dart' show newSchoolId;

String _t(Object? value) => value?.toString() ?? '';

/// Réviser avec des cartes : une question, on réfléchit, on retourne.
class FlashCardsPage extends StatefulWidget {
  const FlashCardsPage({
    super.key,
    this.workshop = const Workshop(),
    this.user,
  });
  final Workshop workshop;
  final String? user;

  @override
  State<FlashCardsPage> createState() => _FlashCardsPageState();
}

class _FlashCardsPageState extends State<FlashCardsPage> {
  static const _shelf = WorkshopShelf('cartes');
  late final String _user = widget.user ?? supabase.auth.currentUser?.id ?? '';
  List<Line> _packs = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final packs = await _shelf.all(_user);
    if (mounted) setState(() => _packs = packs);
  }

  Future<void> _new() async {
    final data = await schoolForm(context, 'Nouvelles cartes', const [
      SchoolField('subject', 'Matière'),
      SchoolField('topic', 'Ce que je veux réviser'),
      SchoolField('level', 'Classe ou niveau'),
    ]);
    if (data == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final made = await widget.workshop.make('cartes', {...data, 'count': 12});
      final pack = {
        ...made,
        'id': newSchoolId(),
        'subject': data['subject'],
        'known': <int>[],
      };
      await _shelf.keep(_user, pack);
      await _read();
      if (mounted) await _open(pack);
    } catch (error) {
      if (mounted) showMsg(context, workshopError(error), isError: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _open(Line pack) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            CardsView(pack: pack, onKeep: (p) => _shelf.keep(_user, p)),
      ),
    );
    await _read();
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Cartes de révision',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Lis la question, réponds dans ta tête, puis retourne la carte.',
          style: TextStyle(color: Nuit.soft),
        ),
        const SizedBox(height: 14),
        EnvolButton(
          label: _busy ? 'Préparation…' : 'Nouvelles cartes',
          busy: _busy,
          onPressed: _new,
        ),
        const SizedBox(height: 14),
        if (_packs.isEmpty)
          const SchoolEmpty(
            Icons.style_rounded,
            'Aucune carte',
            'Tes cartes restent sur cet appareil, même sans Internet.',
          ),
        for (final (i, p) in _packs.indexed)
          GlowRow(
            icon: Icons.style_rounded,
            color: Nuit.at(i),
            title: _t(p['title']),
            subtitle:
                '${p['subject']} · ${(p['known'] as List).length} / ${(p['cards'] as List).length} ${tr('sues')}',
            onTap: () => _open(p),
            trailing: IconButton(
              tooltip: tr('Supprimer'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () async {
                await _shelf.drop(_user, p['id']);
                await _read();
              },
            ),
          ),
      ],
    ),
  );
}

class CardsView extends StatefulWidget {
  const CardsView({super.key, required this.pack, required this.onKeep});
  final Line pack;
  final Future<void> Function(Line pack) onKeep;

  @override
  State<CardsView> createState() => _CardsViewState();
}

class _CardsViewState extends State<CardsView> {
  late final _cards = widget.pack['cards'] as List;
  late final Set<int> _known = {
    for (final i in widget.pack['known'] as List) (i as num).toInt(),
  };

  /// D'abord ce qui n'est pas encore su ; une carte ratée revient à la fin.
  late List<int> _pile = _start();
  bool _back = false;

  List<int> _start() => [
    for (var i = 0; i < _cards.length; i++)
      if (!_known.contains(i)) i,
  ];

  void _answer(bool known) {
    setState(() {
      final card = _pile.removeAt(0);
      known ? _known.add(card) : _pile.add(card);
      _back = false;
    });
    unawaited(widget.onKeep({...widget.pack, 'known': _known.toList()}));
  }

  void _again() {
    setState(() {
      _known.clear();
      _pile = _start();
    });
    unawaited(widget.onKeep({...widget.pack, 'known': <int>[]}));
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Cartes de révision',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.user(
          '${widget.pack['title']} · ${_known.length} / ${_cards.length}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Nuit.soft),
        ),
        const SizedBox(height: 14),
        if (_pile.isEmpty) ...[
          const SchoolEmpty(
            Icons.celebration_rounded,
            'Tu sais toutes les cartes',
            'Refais-les dans quelques jours pour ne pas oublier.',
          ),
          EnvolButton(label: 'Recommencer', onPressed: _again),
        ] else ...[
          Semantics(
            button: true,
            child: GlowCard(
              color: _back ? Nuit.vert : Nuit.violet,
              onTap: () => setState(() => _back = !_back),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 230),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text.user(
                      _t(
                        (_cards[_pile.first] as Map)[_back ? 'back' : 'front'],
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 21,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _back ? 'La réponse' : 'Touche pour voir la réponse',
                      style: const TextStyle(color: Nuit.soft, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_back)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _answer(false),
                    child: const Text('À revoir'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _answer(true),
                    child: const Text('Je savais'),
                  ),
                ),
              ],
            ),
        ],
      ],
    ),
  );
}

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/chat_service.dart';
import '../utils/ui_helpers.dart';
import 'nuit.dart';

/// Un vote : qui, et quelle réponse.
typedef PollVote = ({String user, int choice});

/// Le sondage dans la bulle. Le résultat bouge à chaque vote.
class PollContent extends StatelessWidget {
  const PollContent({
    super.key,
    required this.options,
    required this.votes,
    required this.me,
    required this.ink,
    required this.nameOf,
    this.onVote,
  });
  final List<String> options;
  final List<PollVote> votes;
  final String me;
  final Color ink;
  final String Function(String user) nameOf;

  /// Reçoit le choix, ou null pour retirer son vote.
  final ValueChanged<int?>? onVote;

  void _showVoters(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .6,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            for (var i = 0; i < options.length; i++) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(
                  options[i],
                  style: const TextStyle(
                    color: Color(0xFF8EE9F7),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                [
                      for (final vote in votes)
                        if (vote.choice == i)
                          vote.user == me ? 'Toi' : nameOf(vote.user),
                    ].join(', ').isEmpty
                    ? 'Aucun vote'
                    : [
                        for (final vote in votes)
                          if (vote.choice == i)
                            vote.user == me ? 'Toi' : nameOf(vote.user),
                      ].join(', '),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final mine = votes.where((v) => v.user == me).firstOrNull?.choice;
    final still = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      width: 260,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < options.length; i++)
            () {
              final count = votes.where((v) => v.choice == i).length;
              final share = votes.isEmpty ? 0.0 : count / votes.length;
              final percent = '${(share * 100).round()} %';
              return Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Semantics(
                  button: true,
                  selected: mine == i,
                  label:
                      '${options[i]}, $count vote${count > 1 ? 's' : ''}, $percent',
                  excludeSemantics: true,
                  child: Material(
                    color: Colors.black.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onVote == null
                          ? null
                          : () => onVote!(mine == i ? null : i),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: AnimatedFractionallySizedBox(
                                duration: Duration(
                                  milliseconds: still ? 0 : 420,
                                ),
                                curve: Curves.easeOutCubic,
                                widthFactor: share,
                                heightFactor: 1,
                                child: ColoredBox(
                                  color: Colors.white.withValues(alpha: .38),
                                ),
                              ),
                            ),
                          ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 46),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    mine == i
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    size: 19,
                                    color: ink,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      options[i],
                                      style: TextStyle(
                                        color: ink,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    percent,
                                    style: TextStyle(color: ink, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }(),
          TextButton(
            onPressed: votes.isEmpty ? null : () => _showVoters(context),
            style: TextButton.styleFrom(
              foregroundColor: ink,
              disabledForegroundColor: ink.withValues(alpha: .8),
              padding: EdgeInsets.zero,
            ),
            child: Text(
              votes.isEmpty
                  ? 'Touche une réponse pour voter'
                  : '${votes.length} vote${votes.length > 1 ? 's' : ''} · voir qui a voté',
            ),
          ),
        ],
      ),
    );
  }
}

/// Préparer un sondage : une question, de 2 à 6 réponses.
class PollPage extends StatefulWidget {
  const PollPage({super.key});

  @override
  State<PollPage> createState() => _PollPageState();
}

class _PollPageState extends State<PollPage> {
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  String? _problem;

  @override
  void dispose() {
    _question.dispose();
    for (final option in _options) {
      option.dispose();
    }
    super.dispose();
  }

  void _done() {
    final question = _question.text.trim();
    final options = [
      for (final option in _options)
        if (option.text.trim().isNotEmpty) option.text.trim(),
    ];
    final problem = question.isEmpty
        ? 'Écris ta question.'
        : options.length < 2
        ? 'Écris au moins deux réponses.'
        : {for (final o in options) o.toLowerCase()}.length < options.length
        ? 'Deux réponses sont pareilles.'
        : null;
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    Navigator.pop(context, (question: question, options: options));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Nouveau sondage')),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        TextField(
          controller: _question,
          autofocus: true,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Ta question'),
        ),
        for (var i = 0; i < _options.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextField(
              controller: _options[i],
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Réponse ${i + 1}',
                counterText: '',
              ),
            ),
          ),
        if (_options.length < 6)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () =>
                  setState(() => _options.add(TextEditingController())),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Ajouter une réponse'),
            ),
          ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Les membres de la discussion voient qui a voté quoi.',
            style: TextStyle(color: Nuit.soft, fontSize: 13),
          ),
        ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _problem!,
              style: const TextStyle(color: Color(0xFFFF9BC2)),
            ),
          ),
        FilledButton(onPressed: _done, child: const Text('Envoyer')),
      ],
    ),
  );
}

/// Les textes d'un message avant ses modifications.
Future<void> showMessageHistory(
  BuildContext context, {
  required Map<String, dynamic> message,
  Future<List<({String body, DateTime at})>> Function(String id) load =
      ChatService.history,
}) {
  final future = load(message['id'].toString());
  Widget line(String label, String? at, String body) {
    final time = DateTime.tryParse(at ?? '')?.toLocal();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            time == null
                ? label
                : '$label · ${DateFormat('HH:mm').format(time)}',
            style: const TextStyle(
              color: Color(0xFF8EE9F7),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(body, style: const TextStyle(fontSize: 16)),
        ],
      ),
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .7,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Historique du message',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              FutureBuilder(
                future: future,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: Text('Historique indisponible pour le moment.'),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final before = snapshot.data!;
                  return Column(
                    children: [
                      if (before.isEmpty)
                        line(
                          'Avant',
                          null,
                          'Texte non gardé (message ancien).',
                        ),
                      for (final entry in before)
                        line('Avant', entry.at.toIso8601String(), entry.body),
                      line(
                        'Maintenant',
                        message['edited_at']?.toString(),
                        message['body'].toString(),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Le bouton « Transcrire » sous un vocal, puis son texte.
class VoiceTranscript extends StatefulWidget {
  const VoiceTranscript({
    super.key,
    required this.messageId,
    required this.ink,
    this.load = ChatService.transcribe,
  });
  final String messageId;
  final Color ink;
  final Future<String> Function(String id) load;

  @override
  State<VoiceTranscript> createState() => _VoiceTranscriptState();
}

class _VoiceTranscriptState extends State<VoiceTranscript> {
  static final _known = <String, String>{};
  late String? _text = _known[widget.messageId];
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      final text = await widget.load(widget.messageId);
      _known[widget.messageId] = text;
      if (mounted) setState(() => _text = text);
    } catch (error) {
      if (mounted) {
        showMsg(context, ChatService.transcribeError(error), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    if (text == null) {
      return TextButton.icon(
        onPressed: _busy ? null : _start,
        style: TextButton.styleFrom(
          foregroundColor: widget.ink,
          disabledForegroundColor: widget.ink,
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
        icon: _busy
            ? SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: widget.ink,
                ),
              )
            : const Icon(Icons.notes_rounded, size: 19),
        label: Text(_busy ? 'Transcription…' : 'Transcrire'),
      );
    }
    return Container(
      width: 260,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.only(top: 7),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: widget.ink.withValues(alpha: .25)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text.isEmpty ? 'Aucune parole entendue.' : text,
            style: TextStyle(color: widget.ink, fontSize: 15),
          ),
          Text(
            'Écrit par l’IA, il peut y avoir des erreurs.',
            style: TextStyle(
              color: widget.ink.withValues(alpha: .75),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

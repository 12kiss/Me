import 'dart:async';

import 'package:file_picker/file_picker.dart';

import '../config/supabase_config.dart';
import '../services/project_ai.dart';
import '../ui.dart';
import '../utils/ui_helpers.dart';
import '../widgets/ai_links.dart';
import '../widgets/nuit.dart';

/// Poser une question sur le code et les documents de COLOMBE.
class ProjectAiPage extends StatefulWidget {
  const ProjectAiPage({super.key, this.preview});

  /// Pour les essais : l'état, sans serveur.
  final Map<String, dynamic>? preview;

  @override
  State<ProjectAiPage> createState() => _ProjectAiPageState();
}

class _ProjectAiPageState extends State<ProjectAiPage> {
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <ProjectTurn>[];
  Map<String, dynamic>? _status;
  bool _asking = false;
  bool _refused = false;
  int? _preparing;

  static const _ideas = [
    'Comment un élève mineur est-il protégé ?',
    'Où est géré l’appel vidéo ?',
    'Que fait la dernière mise à jour ?',
  ];

  @override
  void initState() {
    super.initState();
    _status = widget.preview;
    if (widget.preview == null) unawaited(_load());
  }

  @override
  void dispose() {
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final status = await ProjectAi.status();
      if (mounted) setState(() => _status = status);
    } catch (_) {
      if (mounted) setState(() => _refused = _status == null);
    }
  }

  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> _ask([String? idea]) async {
    final question = (idea ?? _question.text).trim();
    if (question.length < 2 || _asking) return;
    final before = [..._turns];
    setState(() {
      _turns.add((mine: true, text: question, sources: const []));
      _asking = true;
      _question.clear();
    });
    _down();
    try {
      final answer = await ProjectAi.ask(question, before);
      if (mounted) setState(() => _turns.add(answer));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _turns.removeLast();
        _question.text = question;
      });
      showMsg(context, ProjectAi.explain(error), isError: true);
    } finally {
      if (mounted) {
        setState(() => _asking = false);
        _down();
      }
    }
  }

  Future<void> _add() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ProjectAi.extensions,
      );
      if (file == null || !mounted) return;
      setState(() => _preparing = 0);
      await ProjectAi.add(file.name, await file.readAsBytes(), (left) {
        if (mounted) setState(() => _preparing = left);
      });
      if (mounted) showMsg(context, 'L’IA connaît maintenant ce document.');
    } catch (error) {
      if (mounted) showMsg(context, ProjectAi.explain(error), isError: true);
    } finally {
      if (mounted) {
        setState(() => _preparing = null);
        unawaited(_load());
      }
    }
  }

  Future<void> _remove(Object id) async {
    try {
      await supabase.rpc('colombe_rag_document_remove', params: {'p_id': id});
      await _load();
    } catch (_) {
      if (mounted) showMsg(context, 'Action impossible.', isError: true);
    }
  }

  Widget _known(Map<String, dynamic> status) {
    final languages = status['languages'] as List? ?? const [];
    final documents = status['documents'] as List? ?? const [];
    final pending = (status['pending'] as num? ?? 0).toInt();
    return GlowCard(
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const GlowIcon(Icons.hub_rounded, color: Nuit.violet),
        title: const Text(
          'Ce qu’elle connaît',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          pending > 0
              ? '${status['files']} fichiers, $pending passages à préparer'
              : '${status['files']} fichiers, ${status['chunks']} passages',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 8, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final repo in status['repos'] as List? ?? const [])
            Text.user(
              '${repo['repo']}${repo['commit'] == null ? '' : ' (${repo['commit']})'}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          const SizedBox(height: 4),
          Text.user(
            languages.map((l) => '${l['name']} ${l['files']}').join(', '),
            style: const TextStyle(color: Nuit.soft, fontSize: 13),
          ),
          const SizedBox(height: 6),
          const Text(
            'Le code se range tout seul à chaque mise à jour.',
            style: TextStyle(color: Nuit.soft, fontSize: 13),
          ),
          const Divider(height: 24),
          for (final document in documents)
            Row(
              children: [
                const Icon(Icons.description_outlined, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text.user('${document['name']}')),
                IconButton(
                  tooltip: tr('Retirer ce document'),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => _remove(document['id'] as Object),
                ),
              ],
            ),
          TextButton.icon(
            onPressed: _preparing == null ? _add : null,
            icon: _preparing == null
                ? const Icon(Icons.note_add_outlined)
                : const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
            label: Text(
              _preparing == null
                  ? 'Ajouter un document'
                  : _preparing == 0
                  ? 'Lecture du document…'
                  : 'Encore $_preparing passages',
            ),
          ),
        ],
      ),
    );
  }

  Widget _turn(ProjectTurn turn) => Align(
    alignment: turn.mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      constraints: const BoxConstraints(maxWidth: 640),
      decoration: BoxDecoration(
        color: turn.mine ? null : Nuit.raised,
        gradient: turn.mine ? Nuit.bulle : null,
        borderRadius: BorderRadius.circular(18),
      ),
      child: turn.mine
          ? Text.user(turn.text, style: const TextStyle(color: Colors.white))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnswerText(turn.text, known: const {}),
                for (final (i, source) in turn.sources.indexed)
                  InkWell(
                    onTap: source.url == null
                        ? null
                        : () => openLink(context, source.url!),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 9),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            source.url == null
                                ? Icons.description_outlined
                                : Icons.code_rounded,
                            size: 17,
                            color: Nuit.aqua,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text.user(
                              '[${i + 1}] ${source.path}:${source.start}-${source.end}',
                              style: const TextStyle(
                                color: Nuit.aqua,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('IA du projet', size: 22)),
    body: _refused
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: Text(
                'Réservé à la direction, avec la double vérification.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                      children: [
                        if (_status case final status?) _known(status),
                        if (_turns.isEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(4, 18, 4, 10),
                            child: Text(
                              'Pose une question sur ton code ou tes documents. Chaque réponse montre les lignes qui ont servi.',
                              style: TextStyle(color: Nuit.soft),
                            ),
                          ),
                          for (final idea in _ideas)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: ActionChip(
                                  label: Text(idea),
                                  onPressed: () => _ask(tr(idea)),
                                ),
                              ),
                            ),
                        ],
                        for (final turn in _turns) _turn(turn),
                        if (_asking)
                          const Padding(
                            padding: EdgeInsets.all(14),
                            child: Text(
                              'Je cherche dans le projet…',
                              style: TextStyle(color: Nuit.soft),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _question,
                              minLines: 1,
                              maxLines: 5,
                              maxLength: 1500,
                              onSubmitted: (_) => _ask(),
                              textInputAction: TextInputAction.send,
                              decoration: InputDecoration(
                                hintText: tr('Ta question sur le projet'),
                                counterText: '',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            tooltip: tr('Envoyer'),
                            onPressed: _asking ? null : _ask,
                            icon: const Icon(Icons.arrow_upward_rounded),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
  );
}

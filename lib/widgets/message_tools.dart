import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../services/campus.dart';
import '../services/language_service.dart';
import '../services/message_outbox_service.dart';
import '../services/workshop.dart';
import '../ui.dart';
import '../utils/ui_helpers.dart';
import 'nuit.dart';
import 'school_form.dart';
import 'school_reads.dart';
import 'school_spaces.dart';

const _agreed = 'colombe_traduction_ok', _last = 'colombe_traduction_langue';

/// Traduit un message, sans le changer pour les autres.
Future<void> showTranslation(
  BuildContext context,
  String text, {
  Workshop workshop = const Workshop(),
}) async {
  final prefs = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  if (prefs.getBool(_agreed) != true) {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Traduire ce message ?'),
        content: const Text(
          'Pour le traduire, COLOMBE envoie le texte de ce message à un service extérieur. Rien d’autre ne part. L’autre personne ne le sait pas : évitez pour un message très personnel.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Traduire'),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    await prefs.setBool(_agreed, true);
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _Translation(
      text: text,
      first: prefs.getString(_last) ?? LanguageService.code.value,
      workshop: workshop,
    ),
  );
}

class _Translation extends StatefulWidget {
  const _Translation({
    required this.text,
    required this.first,
    required this.workshop,
  });
  final String text, first;
  final Workshop workshop;

  @override
  State<_Translation> createState() => _TranslationState();
}

class _TranslationState extends State<_Translation> {
  late String _to = LanguageService.languages.containsKey(widget.first)
      ? widget.first
      : 'fr';
  final _done = <String, String>{};
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_go());
  }

  Future<void> _go() async {
    final to = _to;
    setState(() => _problem = null);
    if (_done.containsKey(to)) return;
    try {
      final said = await widget.workshop.translate(widget.text, to);
      if (mounted) setState(() => _done[to] = said);
    } catch (error) {
      if (mounted) setState(() => _problem = workshopError(error));
    }
  }

  Future<void> _pick(String to) async {
    _to = to;
    unawaited(_go());
    await (await SharedPreferences.getInstance()).setString(_last, to);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _to,
            decoration: InputDecoration(labelText: tr('Traduire en')),
            items: [
              for (final e in LanguageService.languages.entries)
                DropdownMenuItem(value: e.key, child: Text.user(e.value)),
            ],
            onChanged: (v) => _pick(v!),
          ),
          const SizedBox(height: 16),
          if (_problem case final problem?)
            Text(problem)
          else if (_done[_to] case final said?)
            SelectionArea(
              child: Text.user(
                said,
                style: const TextStyle(fontSize: 18, height: 1.4),
              ),
            )
          else
            const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 14),
          const Text(
            'Traduction automatique : elle peut se tromper.',
            style: TextStyle(color: Nuit.soft, fontSize: 13),
          ),
        ],
      ),
    ),
  );
}

/// Les messages que COLOMBE enverra plus tard, à ma place.
class ScheduledApi {
  const ScheduledApi();
  Future<List<Line>> list(String conversation) async => List<Line>.from(
    await supabase.rpc(
      'colombe_scheduled',
      params: {'p_conversation': conversation},
    ) as List,
  );
  Future<void> add(String conversation, String body, DateTime at) =>
      supabase.rpc(
        'colombe_schedule',
        params: {
          'p_id': MessageOutboxService.newClientMessageId(),
          'p_conversation': conversation,
          'p_body': body,
          'p_at': at.toUtc().toIso8601String(),
        },
      );
  Future<void> stop(String id) =>
      supabase.rpc('colombe_unschedule', params: {'p_id': id});
}

class ScheduledPage extends StatefulWidget {
  const ScheduledPage({
    super.key,
    required this.conversation,
    this.text = '',
    this.api = const ScheduledApi(),
    this.onAdded,
  });
  final String conversation;

  /// Ce qui est déjà écrit dans la discussion.
  final String text;
  final ScheduledApi api;
  final VoidCallback? onAdded;

  @override
  State<ScheduledPage> createState() => _ScheduledPageState();
}

class _ScheduledPageState extends State<ScheduledPage> {
  List<Line>? _rows;
  bool _failed = false;
  late String _text = widget.text;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    if (_text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _add());
    }
  }

  Future<void> _load() async {
    try {
      final rows = await widget.api.list(widget.conversation);
      if (mounted) {
        setState(() {
          _rows = rows;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _add() async {
    final soon = DateTime.now().add(const Duration(hours: 1));
    final data = await schoolForm(context, 'Programmer un message', [
      SchoolField('text', 'Message', initial: _text, lines: 5),
      SchoolField(
        'at',
        'Quand l’envoyer',
        kind: FieldKind.moment,
        initial: soon.toIso8601String(),
      ),
    ]);
    if (data == null || !mounted) return;
    final at = DateTime.parse(data['at']!).toLocal();
    if (at.isBefore(DateTime.now())) {
      showMsg(context, 'Choisissez une heure à venir.', isError: true);
      return;
    }
    try {
      await widget.api.add(widget.conversation, data['text']!, at);
      if (_text.isNotEmpty) widget.onAdded?.call();
      _text = '';
      await _load();
    } catch (error) {
      if (!mounted) return;
      showMsg(
        context,
        error.toString().contains('schedule_full')
            ? 'Trente messages attendent déjà. Retirez-en un.'
            : 'Programmation impossible : 60 jours au plus. Vérifiez aussi Internet.',
        isError: true,
      );
    }
  }

  Future<void> _stop(String id) async {
    try {
      await widget.api.stop(id);
      await _load();
    } catch (_) {
      if (mounted) showMsg(context, 'Action impossible.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Messages programmés',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EnvolButton(label: 'Programmer un message', onPressed: _add),
        const SizedBox(height: 14),
        if (_failed)
          GlowRow(
            icon: Icons.cloud_off_rounded,
            color: Nuit.rouge,
            title: 'Chargement impossible',
            subtitle: 'Toucher pour réessayer',
            onTap: _load,
          )
        else if (_rows case final rows?) ...[
          if (rows.isEmpty)
            const SchoolEmpty(
              Icons.schedule_send_rounded,
              'Rien de programmé',
              'Le message part à l’heure choisie, même si votre téléphone est éteint.',
            ),
          for (final r in rows)
            GlowCard(
              child: ListTile(
                leading: const Icon(Icons.schedule_send_rounded),
                title: Text.user(r['body'].toString()),
                subtitle: Text(_when(r['send_at'])),
                trailing: IconButton(
                  tooltip: tr('Retirer'),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => _stop(r['id'].toString()),
                ),
              ),
            ),
        ] else
          const Center(child: CircularProgressIndicator()),
      ],
    ),
  );

  static String _when(Object? value) {
    final at = DateTime.parse(value.toString()).toLocal();
    return '${at.day}/${at.month}/${at.year} · ${at.hour} h ${'${at.minute}'.padLeft(2, '0')}';
  }
}

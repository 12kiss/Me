import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
import '../utils/ui_helpers.dart';
import '../widgets/live_dashboard.dart';
import '../widgets/nuit.dart';

class PlatformConsolePage extends StatefulWidget {
  const PlatformConsolePage({super.key});

  @override
  State<PlatformConsolePage> createState() => _PlatformConsolePageState();
}

class _PlatformConsolePageState extends State<PlatformConsolePage> {
  Map<String, dynamic>? _data;
  Map<String, dynamic>? _live;
  Timer? _timer;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
    unawaited(_loadLive());
    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_loadLive()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadLive() async {
    try {
      final result = await supabase.rpc('colombe_dashboard');
      if (mounted) {
        setState(() => _live = Map<String, dynamic>.from(result as Map));
      }
    } catch (_) {
      // Les derniers chiffres lus restent affichés.
    }
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    try {
      final result = await supabase.rpc('colombe_platform_console');
      if (mounted) {
        setState(() => _data = Map<String, dynamic>.from(result as Map));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Console indisponible ou accès refusé.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Map<String, dynamic>> _rows(String key) =>
      (_data?[key] as List? ?? const [])
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();

  Future<void> _review(String id) async {
    try {
      await supabase.rpc('colombe_review_report', params: {'p_id': id});
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Signalement non modifié.')),
        );
      }
    }
  }

  static const _states = {
    'pending': 'Abonnement en attente',
    'trial': 'Période d’essai',
    'active': 'Abonnement actif',
    'expired': 'Abonnement expiré',
  };

  String _day(Object? value) =>
      formatChatListTime(DateTime.tryParse(value?.toString() ?? ''));

  Widget _section(
    IconData icon,
    Color color,
    String title,
    String subtitle,
    List<Widget> rows,
  ) => GlowCard(
    color: color,
    child: ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      leading: GlowIcon(icon, color: color, size: 44),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle),
      children: rows.isEmpty
          ? const [
              Padding(
                padding: EdgeInsets.all(16),
                child: Text('Rien pour le moment.'),
              ),
            ]
          : rows,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final counts = _data?['counts'] as Map? ?? const {};
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Console COLOMBE'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_live != null) LiveDashboard(data: _live!),
                _section(
                  Icons.domain_rounded,
                  Nuit.cyan,
                  'Établissements',
                  '${counts['schools'] ?? 0} au total',
                  [
                    for (final school in _rows('schools'))
                      ListTile(
                        leading: const Icon(Icons.school_rounded),
                        title: Text(
                          '${school['name']} · ${school['country_code']}',
                        ),
                        subtitle: Text(
                          _states[school['status']] ?? 'Sans abonnement',
                        ),
                      ),
                  ],
                ),
                _section(
                  Icons.flag_rounded,
                  Nuit.rouge,
                  'Signalements',
                  '${counts['pending_reports'] ?? 0} à examiner',
                  [
                    for (final report in _rows('reports'))
                      ListTile(
                        title: Text(report['reason'].toString()),
                        subtitle: Text(
                          '${report['status'] == 'pending' ? 'À examiner' : 'Examiné'} · ${_day(report['created_at'])}',
                        ),
                        trailing: report['status'] == 'pending'
                            ? TextButton(
                                onPressed: () =>
                                    _review(report['id'].toString()),
                                child: const Text('Marquer examiné'),
                              )
                            : const Icon(Icons.verified_rounded),
                      ),
                  ],
                ),
                _section(
                  Icons.history_rounded,
                  Nuit.violet,
                  'Journal des interventions',
                  'Qui a fait quoi, et quand',
                  [
                    for (final entry in _rows('audit'))
                      ListTile(
                        title: Text(entry['action'].toString()),
                        subtitle: Text(
                          '${_day(entry['created_at'])} · ${entry['actor_id'] ?? 'Système'}',
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

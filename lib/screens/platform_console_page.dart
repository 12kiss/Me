import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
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
                GlowRow(
                  icon: Icons.domain_rounded,
                  color: Nuit.cyan,
                  title: 'Établissements',
                  subtitle: '${counts['schools'] ?? 0}',
                ),
                GlowRow(
                  icon: Icons.flag_rounded,
                  color: Nuit.rouge,
                  title: 'Signalements en attente',
                  subtitle: '${counts['pending_reports'] ?? 0}',
                ),
                ExpansionTile(
                  title: const Text('Établissements'),
                  children: [
                    for (final school in _rows('schools'))
                      ListTile(
                        title: Text(
                          '${school['name']} · ${school['country_code']}',
                        ),
                        subtitle: Text(
                          '${school['status'] ?? 'Sans abonnement'}',
                        ),
                      ),
                  ],
                ),
                ExpansionTile(
                  title: const Text('Signalements'),
                  children: [
                    for (final report in _rows('reports'))
                      ListTile(
                        title: Text(report['reason'].toString()),
                        subtitle: Text(
                          '${report['status']} · ${report['created_at']}',
                        ),
                        trailing: report['status'] == 'pending'
                            ? TextButton(
                                onPressed: () =>
                                    _review(report['id'].toString()),
                                child: const Text('Marquer examiné'),
                              )
                            : null,
                      ),
                  ],
                ),
                ExpansionTile(
                  title: const Text('Journal des interventions'),
                  children: [
                    for (final entry in _rows('audit'))
                      ListTile(
                        title: Text(entry['action'].toString()),
                        subtitle: Text(
                          '${entry['created_at']} · ${entry['actor_id'] ?? 'Système'}',
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

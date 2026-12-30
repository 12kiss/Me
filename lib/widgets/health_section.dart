import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';

import '../config/supabase_config.dart';
import '../ui.dart';
import '../utils/ui_helpers.dart';
import 'nuit.dart';

/// Console : la dernière copie, la place qui reste et les pannes.
class HealthSection extends StatefulWidget {
  const HealthSection({super.key, this.load, this.rescue, this.solve});
  final Future<Map<String, dynamic>> Function()? load;
  final Future<String> Function()? rescue;
  final Future<void> Function(int id)? solve;

  @override
  State<HealthSection> createState() => _HealthSectionState();
}

class _HealthSectionState extends State<HealthSection> {
  Map<String, dynamic>? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = widget.load != null
          ? await widget.load!()
          : Map<String, dynamic>.from(
              await supabase.rpc('colombe_health') as Map,
            );
      if (mounted) {
        setState(() {
          _data = data;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _solve(int id) async {
    try {
      widget.solve != null
          ? await widget.solve!(id)
          : await supabase.rpc('colombe_crash_solved', params: {'p_id': id});
      await _load();
    } catch (_) {
      if (mounted) showMsg(context, 'Action impossible.', isError: true);
    }
  }

  Future<void> _rescue() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clé de secours'),
        content: const Text(
          'Cette clé ouvre toutes les sauvegardes. Regarde autour de toi, écris-la sur un papier et range-le en lieu sûr. Ne l’envoie à personne.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Montrer la clé'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    try {
      final secret = widget.rescue != null
          ? await widget.rescue!()
          : await supabase.rpc('colombe_rescue_key') as String;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Clé de secours'),
          content: SelectableText(
            // Par groupes de quatre : plus facile à recopier sans erreur.
            secret.replaceAllMapped(RegExp('.{4}'), (m) => '${m[0]} ').trim(),
            style: const TextStyle(fontSize: 18, height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: secret)),
              child: const Text('Copier'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('C’est noté'),
            ),
          ],
        ),
      );
      await _load();
    } catch (_) {
      if (mounted) showMsg(context, 'Action impossible.', isError: true);
    }
  }

  static DateTime? _at(Object? value) =>
      DateTime.tryParse(value?.toString() ?? '');

  static double _part(Map<String, dynamic> place) =>
      (place['used'] as num) / (place['allowed'] as num);

  Widget _place(Map<String, dynamic> place) {
    final (icon, title, bytes) = switch (place['key']) {
      'online' => (Icons.bolt_rounded, 'En ligne en même temps', false),
      'people' => (Icons.groups_rounded, 'Personnes actives ce mois', false),
      'base' => (Icons.storage_rounded, 'Place des données', true),
      _ => (Icons.photo_library_rounded, 'Photos et fichiers', true),
    };
    String count(Object? value) => bytes
        ? '${((value as num) / 1e6).ceil()} Mo'
        : '$value'.replaceAllMapped(
            RegExp(r'(\d)(?=(\d{3})+$)'),
            (m) => '${m[1]} ',
          );
    final part = _part(place);
    final color = part >= .9
        ? Nuit.alerte
        : part >= .7
        ? Nuit.orange
        : Nuit.vert;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.user('${count(place['used'])} / ${count(place['allowed'])}'),
          if (place['key'] == 'online') Text('Record : ${place['peak']}'),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: part.clamp(0.01, 1),
              minHeight: 6,
              color: color,
              backgroundColor: color.withValues(alpha: .18),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      return _failed
          ? GlowRow(
              icon: Icons.monitor_heart_rounded,
              color: Nuit.orange,
              title: 'Santé de COLOMBE',
              subtitle: 'Lecture impossible. Touche pour réessayer.',
              onTap: _load,
            )
          : const SizedBox.shrink();
    }
    final backup = data['backup'] as Map?;
    final saved = _at(backup?['finished_at']), away = _at(data['away']);
    final late =
        saved == null || DateTime.now().difference(saved).inHours >= 30;
    final crashes = [
      for (final crash in data['crashes'] as List? ?? const [])
        Map<String, dynamic>.from(crash as Map),
    ];
    final open = crashes.where((c) => c['solved_at'] == null).length;
    final places = [
      for (final place in data['capacity'] as List? ?? const [])
        Map<String, dynamic>.from(place as Map),
    ];
    final fullest = places.fold(0.0, (most, p) => max(most, _part(p)));
    final care = late || open > 0 || fullest >= .7;
    return GlowCard(
      color: care ? Nuit.orange : Nuit.vert,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: GlowIcon(
          Icons.monitor_heart_rounded,
          color: care ? Nuit.orange : Nuit.vert,
          size: 44,
        ),
        title: const Text(
          'Santé de COLOMBE',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          late
              ? 'Sauvegarde en retard'
              : fullest >= .7
              ? 'Bientôt plein'
              : open == 0
              ? 'Tout va bien'
              : open == 1
              ? 'Une panne à réparer'
              : '$open pannes à réparer',
        ),
        children: [
          ListTile(
            leading: Icon(
              late ? Icons.warning_rounded : Icons.cloud_done_rounded,
              color: late ? Nuit.orange : Nuit.vert,
            ),
            title: const Text('Dernière sauvegarde'),
            subtitle: Text(
              saved == null
                  ? 'Aucune pour le moment'
                  : '${formatChatListTime(saved)} · ${backup?['tables']} tables · ${backup?['rows']} lignes',
            ),
          ),
          ListTile(
            leading: Icon(
              away == null ? Icons.cloud_off_rounded : Icons.verified_rounded,
              color: away == null ? Nuit.orange : Nuit.vert,
            ),
            title: const Text('Copie hors de Supabase'),
            subtitle: Text(
              away == null
                  ? 'Pas encore : il faut le dépôt privé des sauvegardes'
                  : formatChatListTime(away),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.key_rounded),
            title: const Text('Clé de secours'),
            subtitle: Text(
              data['key_seen'] == null
                  ? 'À noter sur un papier. Sans elle, une sauvegarde ne s’ouvre pas.'
                  : 'Déjà montrée. Garde bien ton papier.',
            ),
            onTap: _rescue,
          ),
          for (final place in places) _place(place),
          if (places.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                'Limites de l’offre Supabase. COLOMBE t’avertit à 70 % et à 90 %. Le trafic Internet ne se voit que sur Supabase.',
                style: TextStyle(fontSize: 12, color: Nuit.soft),
              ),
            ),
          const Divider(),
          if (crashes.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aucune panne signalée.'),
            ),
          for (final crash in crashes)
            ExpansionTile(
              shape: const Border(),
              title: Text.user(
                crash['message'].toString(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                'Vue ${crash['times']} fois · personnes touchées : ${crash['people']} · ${formatChatListTime(_at(crash['last_at']))}',
              ),
              trailing: crash['solved_at'] == null
                  ? TextButton(
                      onPressed: () => _solve((crash['id'] as num).toInt()),
                      child: const Text('Réparé'),
                    )
                  : const Icon(Icons.done_rounded),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    '${(crash['builds'] as List).join(', ')} · ${(crash['devices'] as List).join(', ')}\n\n${crash['message']}\n\n${crash['stack']}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

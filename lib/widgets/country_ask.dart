import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../ui.dart';
import 'nuit.dart';

/// Une seule question, une seule fois : le pays. Il sert au tableau en direct,
/// qui montre des totaux et jamais un nom.
class CountryAsk extends StatefulWidget {
  const CountryAsk({super.key});

  @override
  State<CountryAsk> createState() => _CountryAskState();
}

class _CountryAskState extends State<CountryAsk> {
  bool _ask = false;

  String get _key => 'colombe_country_asked_${supabase.auth.currentUser?.id}';

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_key) ?? false) return;
      final account = await supabase.rpc('colombe_my_account') as Map;
      if (account['country_code'] != null) {
        await prefs.setBool(_key, true);
      } else if (mounted) {
        setState(() => _ask = true);
      }
    } catch (_) {
      // On demandera une autre fois.
    }
  }

  Future<void> _close() async {
    setState(() => _ask = false);
    await (await SharedPreferences.getInstance()).setBool(_key, true);
  }

  Future<void> _choose() async {
    List<Map<String, dynamic>> all;
    try {
      all = await supabase
          .from('countries')
          .select('code, name')
          .order('name', ascending: true);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    // Le Congo et ses voisins d'abord.
    const near = ['CD', 'CG', 'UG', 'RW', 'BI', 'TZ', 'ZM', 'AO', 'CF', 'SS'];
    final sorted = [
      for (final code in near) ...all.where((row) => row['code'] == code),
      ...all.where((row) => !near.contains(row['code'])),
    ];
    final code = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .7,
          child: ListView.builder(
            itemCount: sorted.length,
            itemBuilder: (_, i) => ListTile(
              title: Text.user('${sorted[i]['name']}'),
              onTap: () => Navigator.pop(context, '${sorted[i]['code']}'),
            ),
          ),
        ),
      ),
    );
    if (code == null) return;
    try {
      await supabase.rpc('colombe_set_country', params: {'p_code': code});
      if (mounted) await _close();
    } catch (_) {
      // La question reste affichée.
    }
  }

  @override
  Widget build(BuildContext context) => !_ask
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
          child: GlowCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
              child: Row(
                children: [
                  const Icon(Icons.public_rounded, color: Nuit.aqua),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Dans quel pays es-tu ?')),
                  TextButton(onPressed: _choose, child: const Text('Choisir')),
                  IconButton(
                    tooltip: tr('Ne pas indiquer'),
                    onPressed: _close,
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
                ],
              ),
            ),
          ),
        );
}

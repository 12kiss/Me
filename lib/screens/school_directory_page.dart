import 'package:material_ui/material_ui.dart';

import '../widgets/nuit.dart';
import '../widgets/school_orbit.dart';

typedef DirectoryRow = Map<String, dynamic>;

class SchoolDirectoryPage extends StatefulWidget {
  const SchoolDirectoryPage({
    super.key,
    required this.countries,
    required this.schools,
    required this.requests,
    required this.memberships,
    required this.onRequest,
    required this.onChildRequest,
  });
  final List<DirectoryRow> countries, schools, requests, memberships;
  final Future<bool> Function(BuildContext, DirectoryRow) onRequest;
  final Future<bool> Function(BuildContext, DirectoryRow) onChildRequest;
  @override
  State<SchoolDirectoryPage> createState() => _SchoolDirectoryPageState();
}

class _SchoolDirectoryPageState extends State<SchoolDirectoryPage> {
  static const _dialCodes = {
    'CD': '+243',
    'CG': '+242',
    'BI': '+257',
    'NL': '+31',
    'FR': '+33',
    'BE': '+32',
    'RW': '+250',
    'KE': '+254',
    'UG': '+256',
    'ZA': '+27',
    'GB': '+44',
    'US': '+1',
  };
  String? _country;
  DirectoryRow? _selected;
  String _query = '';
  String? _status;
  bool _busy = false;

  String _flag(String code) => code.length == 2
      ? String.fromCharCodes(
          code.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 65),
        )
      : '🌐';
  String _name(DirectoryRow r) => (r['name'] ?? r['title'] ?? '').toString();
  void _back() {
    if (_selected != null) {
      setState(() {
        _selected = null;
        _status = null;
      });
    } else if (_country != null) {
      setState(() {
        _country = null;
        _query = '';
      });
    } else {
      Navigator.pop(context);
    }
  }

  Widget _card({required Widget child, VoidCallback? onTap, Color? color}) =>
      GlowCard(
        color: color ?? Nuit.cyan,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: child,
        ),
      );

  Future<void> _send() async {
    if (_selected == null || _busy) return;
    setState(() => _busy = true);
    try {
      final ok = await widget.onRequest(context, _selected!);
      if (mounted && ok) setState(() => _status = 'En attente');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = _selected;
    final title = school != null
        ? 'Demande d’adhésion'
        : _country == null
        ? 'Choisir un pays'
        : 'Choisir une école';
    final q = _query.trim().toLowerCase();
    final rows = _country == null
        ? widget.countries
              .where(
                (r) => '${_name(r)} ${r['code']}'.toLowerCase().contains(q),
              )
              .toList()
        : widget.schools
              .where(
                (r) =>
                    r['country_code'] == _country &&
                    _name(r).toLowerCase().contains(q),
              )
              .toList();
    return PopScope(
      canPop: _country == null && school == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: _back,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: GlowTitle(title),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (school == null && _country == null) ...[
                  const SchoolOrbit(
                    title: 'Ton école est quelque part ici',
                    subtitle: 'Choisis ton pays pour commencer',
                  ),
                  const SizedBox(height: 18),
                ],
                if (school != null) ...[
                  _card(
                    color: Nuit.of(_name(school)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GlowIcon(
                          Icons.school_rounded,
                          color: Nuit.of(_name(school)),
                          size: 58,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _name(school),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _status == null
                              ? 'Envoyez une demande pour rejoindre cet établissement.'
                              : 'Votre demande pour rejoindre ${_name(school)} · ${_status!}.',
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => widget.onChildRequest(context, school),
                    icon: const Icon(Icons.family_restroom_outlined),
                    label: const Text('Je suis parent : suivre mon enfant'),
                  ),
                  const SizedBox(height: 10),
                  if (_status == null)
                    FilledButton.icon(
                      onPressed: _busy ? null : _send,
                      icon: const Icon(Icons.school_outlined),
                      label: const Text('Demander une adhésion'),
                    )
                  else ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF5CE1F2),
                        ),
                        Expanded(
                          child: Container(
                            height: 2,
                            color: const Color(0xFF5CE1F2),
                          ),
                        ),
                        Icon(
                          _status == 'Validée'
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_checked,
                          color: const Color(0xFF5CE1F2),
                        ),
                        Expanded(
                          child: Container(
                            height: 2,
                            color: const Color(0xFF42566A),
                          ),
                        ),
                        const Icon(
                          Icons.circle_outlined,
                          color: Colors.white60,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Demande envoyée     En attente     Validation',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _status!,
                      style: const TextStyle(color: Color(0xFF5CE1F2)),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.home_outlined),
                      label: const Text('Retour à l’école'),
                    ),
                  ],
                ] else ...[
                  if (_country != null) ...[
                    OutlinedButton.icon(
                      onPressed: _back,
                      icon: const Icon(Icons.public),
                      label: Text('${_flag(_country!)}  ${_country!}  ▾'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    key: ValueKey(_country ?? 'countries'),
                    decoration: InputDecoration(
                      hintText: _country == null
                          ? 'Rechercher un pays'
                          : 'Rechercher une école',
                      prefixIcon: const Icon(Icons.search_rounded),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 18),
                  for (final r in rows)
                    _card(
                      color: Nuit.of(_name(r)),
                      onTap: () {
                        if (_country == null) {
                          setState(() {
                            _country = r['code'].toString();
                            _query = '';
                          });
                        } else {
                          final req = widget.requests
                              .where((x) => x['school_id'] == r['id'])
                              .firstOrNull;
                          final member = widget.memberships.any(
                            (x) => x['school_id'] == r['id'],
                          );
                          setState(() {
                            _selected = r;
                            _status = member || req?['status'] == 'accepted'
                                ? 'Validée'
                                : req?['status'] == 'refused'
                                ? 'Refusée'
                                : req != null
                                ? 'En attente'
                                : null;
                          });
                        }
                      },
                      child: Row(
                        children: [
                          if (_country == null)
                            Container(
                              width: 50,
                              height: 50,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0x33FFFFFF),
                                border: Border.all(
                                  color: Nuit.of(_name(r)),
                                  width: 2,
                                ),
                              ),
                              child: Text(
                                _flag(r['code'].toString()),
                                style: const TextStyle(fontSize: 25),
                              ),
                            )
                          else
                            GlowIcon(
                              Icons.school_rounded,
                              color: Nuit.of(_name(r)),
                              size: 48,
                            ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _name(r),
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (_country != null &&
                                    (r['address']?.toString().isNotEmpty ??
                                        false))
                                  Text(
                                    r['address'].toString(),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13,
                                    ),
                                  ),
                                if (_country != null && r['levels'] is List)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 7),
                                    child: LevelChips(r['levels'] as List),
                                  ),
                              ],
                            ),
                          ),
                          if (_country == null &&
                              _dialCodes.containsKey(r['code']))
                            Text(
                              _dialCodes[r['code']]!,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white70,
                          ),
                        ],
                      ),
                    ),
                  if (rows.isEmpty)
                    const Text('Aucun résultat pour cette recherche.'),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

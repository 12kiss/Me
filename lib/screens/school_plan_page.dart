import 'package:material_ui/material_ui.dart';

import '../widgets/nuit.dart';

typedef PlanDraft = ({String name, String currency, int amountMinor, int days});

/// Lit un prix écrit normalement (« 12,50 ») et le rend en centimes.
int? priceInCents(String text) {
  final clean = text.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.');
  if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(clean)) return null;
  final cents = (double.parse(clean) * 100).round();
  return cents > 0 ? cents : null;
}

/// Créer un tarif : la carte montre tout de suite ce que verra l'école.
class SchoolPlanPage extends StatefulWidget {
  const SchoolPlanPage({super.key});

  @override
  State<SchoolPlanPage> createState() => _SchoolPlanPageState();
}

class _SchoolPlanPageState extends State<SchoolPlanPage> {
  final _name = TextEditingController();
  final _price = TextEditingController();
  String _currency = 'USD';
  int _days = 30;
  String? _problem;

  static const _periods = {30: '1 mois', 90: '3 mois', 365: '1 an'};

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    final cents = priceInCents(_price.text);
    if (name.length < 2 || cents == null) {
      setState(
        () => _problem = name.length < 2
            ? 'Donne un nom à ce tarif.'
            : 'Écris un prix, par exemple 25 ou 12,50.',
      );
      return;
    }
    Navigator.pop<PlanDraft>(context, (
      name: name,
      currency: _currency,
      amountMinor: cents,
      days: _days,
    ));
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: GlowTitle(text, size: 18),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Créer un tarif')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: Nuit.carte,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: const Color(0x59FFFFFF)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66C0267E),
                    blurRadius: 34,
                    offset: Offset(0, 14),
                  ),
                ],
              ),
              child: OnColor(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const GlowIcon(
                          Icons.diamond_rounded,
                          color: Nuit.violet,
                          size: 48,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            _name.text.trim().isEmpty
                                ? 'Nom du tarif'
                                : _name.text.trim(),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    FittedBox(
                      child: Text(
                        '${_price.text.trim().isEmpty ? '0' : _price.text.trim()} $_currency',
                        style: const TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                    Text('pour ${_periods[_days]}'),
                  ],
                ),
              ),
            ),
            _label('Nom'),
            TextField(
              controller: _name,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() => _problem = null),
              decoration: const InputDecoration(
                hintText: 'Exemple : École complète',
                prefixIcon: Icon(Icons.sell_rounded),
                counterText: '',
              ),
            ),
            _label('Prix'),
            TextField(
              controller: _price,
              maxLength: 12,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() => _problem = null),
              decoration: const InputDecoration(
                hintText: 'Exemple : 25',
                prefixIcon: Icon(Icons.payments_rounded),
                counterText: '',
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final (code, name) in const [
                  ('USD', 'Dollar USD'),
                  ('CDF', 'Franc CDF'),
                  ('EUR', 'Euro EUR'),
                ])
                  ChoiceChip(
                    label: Text(name),
                    selected: _currency == code,
                    labelStyle: TextStyle(
                      color: _currency == code ? Nuit.ink : Nuit.fort,
                    ),
                    onSelected: (_) => setState(() => _currency = code),
                  ),
              ],
            ),
            _label('Durée'),
            Wrap(
              spacing: 8,
              children: [
                for (final entry in _periods.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _days == entry.key,
                    labelStyle: TextStyle(
                      color: _days == entry.key ? Nuit.ink : Nuit.fort,
                    ),
                    onSelected: (_) => setState(() => _days = entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _problem!,
                  style: const TextStyle(color: Nuit.alerte),
                ),
              ),
            EnvolButton(label: 'Enregistrer le tarif', onPressed: _done),
          ],
        ),
      ),
    ),
  );
}

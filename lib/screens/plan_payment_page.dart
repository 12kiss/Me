import 'dart:async';

import 'package:url_launcher/url_launcher.dart';

import '../services/plan_payment.dart';
import '../ui.dart';
import '../utils/ui_helpers.dart';
import '../widgets/fee_list.dart';
import '../widgets/nuit.dart';

enum _Step { choose, waiting, paid, failed }

/// Le tarif de l'école, relié à M-Pesa, Airtel Money, Orange Money et Visa.
class PlanPaymentPage extends StatefulWidget {
  const PlanPaymentPage({
    super.key,
    required this.school,
    required this.name,
    this.service = const PlanPayments(),
    this.pause = const Duration(seconds: 5),
  });
  final String school, name;
  final PlanPayments service;
  final Duration pause;

  @override
  State<PlanPaymentPage> createState() => _PlanPaymentPageState();
}

class _PlanPaymentPageState extends State<PlanPaymentPage> {
  final _number = TextEditingController();
  List<Map<String, dynamic>>? _plans;
  Map<String, dynamic>? _subscription;
  bool _open = false, _busy = false;
  String? _problem, _plan;
  PayWay _way = PlanPayments.ways.first;
  _Step _step = _Step.choose;
  int _run = 0;

  static const _looks = {
    'mpesa': (Icons.phone_android_rounded, Nuit.rouge),
    'airtel_money': (Icons.send_to_mobile_rounded, Nuit.rose),
    'orange_money': (Icons.smartphone_rounded, Nuit.orange),
    'card': (Icons.credit_card_rounded, Nuit.bleu),
  };

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _run++;
    _number.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final plans = await widget.service.plans();
      final subscription = await widget.service.subscription(widget.school);
      final open = await widget.service.open().catchError((Object _) => false);
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _subscription = subscription;
        _open = open;
        _plan ??= plans.firstOrNull?['id']?.toString();
        _problem = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _problem = 'Chargement impossible. Vérifie Internet.');
      }
    }
  }

  Future<void> _pay() async {
    final plan = _plan;
    if (plan == null || _busy) return;
    final card = _way.id == 'card';
    final number = card ? null : PlanPayments.phone(_number.text, _way);
    if (!card && number == null) {
      setState(
        () => _problem =
            'Écris un numéro ${_way.name} du Congo, par exemple 0${_way.prefixes.first}0000000.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final started = await widget.service.start(
        widget.school,
        plan,
        _way,
        number,
      );
      if (!mounted) return;
      if (started.url case final url?) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        if (!mounted) return;
      }
      setState(() => _step = _Step.waiting);
      unawaited(_follow(started.id));
    } catch (error) {
      if (mounted) setState(() => _problem = PlanPayments.explain(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Le serveur demande au prestataire, jusqu'à dix minutes.
  Future<void> _follow(String id) async {
    final run = ++_run;
    for (var turn = 0; turn < 120; turn++) {
      await Future<void>.delayed(widget.pause);
      if (!mounted || run != _run) return;
      String state;
      try {
        state = await widget.service.check(id);
      } catch (_) {
        continue;
      }
      if (!mounted || run != _run) return;
      if (state == 'confirmed' || state == 'failed') {
        setState(
          () => _step = state == 'confirmed' ? _Step.paid : _Step.failed,
        );
        if (state == 'confirmed') await _load();
        return;
      }
    }
    if (mounted) {
      setState(() => _step = _Step.choose);
      showMsg(
        context,
        'Pas encore de réponse. Si tu as payé, ton abonnement s’activera tout seul.',
      );
    }
  }

  static String _days(Object? days) => switch (days) {
    30 => '1 mois',
    90 => '3 mois',
    365 => '1 an',
    _ => '$days jours',
  };

  Widget _planCard(Map<String, dynamic> plan) {
    final selected = '${plan['id']}' == _plan;
    return GlowCard(
      selected: selected,
      color: Nuit.violet,
      onTap: () => setState(() => _plan = '${plan['id']}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? Nuit.aqua : Nuit.soft,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.user(
                    '${plan['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    _days(plan['period_days']),
                    style: const TextStyle(color: Nuit.soft, fontSize: 13),
                  ),
                ],
              ),
            ),
            Text(
              money((plan['amount_minor'] as num) / 100, plan['currency']),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(IconData icon, Color color, String title, String text) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_step == _Step.waiting)
                const SizedBox.square(
                  dimension: 64,
                  child: CircularProgressIndicator(strokeWidth: 5),
                )
              else
                GlowIcon(icon, color: color, size: 84),
              const SizedBox(height: 20),
              GlowTitle(title, size: 24),
              const SizedBox(height: 10),
              Text(text, textAlign: TextAlign.center),
              const SizedBox(height: 22),
              if (_step != _Step.waiting)
                EnvolButton(
                  label: _step == _Step.paid ? 'Terminé' : 'Réessayer',
                  onPressed: () => _step == _Step.paid
                      ? Navigator.pop(context)
                      : setState(() => _step = _Step.choose),
                ),
            ],
          ),
        ),
      );

  Widget _choose(List<Map<String, dynamic>> plans) {
    final until = DateTime.tryParse('${_subscription?['valid_until']}');
    final active = _subscription?['status'] == 'active' && until != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
      children: [
        Text.user(widget.name, style: const TextStyle(color: Nuit.soft)),
        if (active)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Abonnement actif jusqu’au ${feeDay(until.toIso8601String())}. Payer maintenant ajoute des jours.',
            ),
          ),
        const SizedBox(height: 14),
        const GlowTitle('Le tarif', size: 19),
        const SizedBox(height: 6),
        if (plans.isEmpty)
          const Text(
            'Aucun tarif n’est publié pour le moment.',
            style: TextStyle(color: Nuit.soft),
          ),
        for (final plan in plans) _planCard(plan),
        if (plans.isNotEmpty) ...[
          const SizedBox(height: 18),
          const GlowTitle('Payer avec', size: 19),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final way in PlanPayments.ways)
                ChoiceChip(
                  avatar: Icon(
                    _looks[way.id]!.$1,
                    size: 19,
                    color: Nuit.tint(_looks[way.id]!.$2, .35),
                  ),
                  label: Text(way.name),
                  selected: way == _way,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _way = way;
                    _problem = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_way.id != 'card')
            TextField(
              controller: _number,
              keyboardType: TextInputType.phone,
              maxLength: 18,
              decoration: InputDecoration(
                labelText: tr('Numéro qui paie'),
                hintText: '0${_way.prefixes.first}0 000 000',
                prefixIcon: const Icon(Icons.phone_rounded),
                counterText: '',
              ),
            ),
          const SizedBox(height: 10),
          Text(
            _way.id == 'card'
                ? 'La page sécurisée du prestataire s’ouvre. Tu écris ta carte là-bas : COLOMBE ne la voit jamais.'
                : 'Ton téléphone te demandera ton code secret. Ne l’écris jamais dans COLOMBE.',
            style: const TextStyle(color: Nuit.soft, fontSize: 13),
          ),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _problem!,
                style: const TextStyle(color: Nuit.alerte),
              ),
            ),
          const SizedBox(height: 18),
          if (_open)
            EnvolButton(
              label: _busy ? 'Un instant…' : 'Payer',
              onPressed: _busy ? null : _pay,
            )
          else
            const Text(
              'Le paiement en ligne n’est pas encore ouvert : aucun argent ne peut être débité.',
              style: TextStyle(color: Nuit.attention),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Tarif et paiement', size: 22)),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: switch (_step) {
          _Step.waiting => _message(
            Icons.hourglass_top_rounded,
            Nuit.orange,
            'Confirme le paiement',
            _way.id == 'card'
                ? 'Termine sur la page du prestataire, puis reviens ici.'
                : 'Regarde le téléphone qui paie et écris ton code secret là-bas.',
          ),
          _Step.paid => _message(
            Icons.check_rounded,
            Nuit.vert,
            'Paiement reçu',
            'L’abonnement de l’école est actif.',
          ),
          _Step.failed => _message(
            Icons.close_rounded,
            Nuit.rouge,
            'Paiement refusé',
            'Le prestataire n’a pas accepté ce paiement. Vérifie ton solde, puis réessaie.',
          ),
          _Step.choose =>
            _plans == null
                ? Center(
                    child: _problem == null
                        ? const CircularProgressIndicator()
                        : TextButton(onPressed: _load, child: Text(_problem!)),
                  )
                : _choose(_plans!),
        },
      ),
    ),
  );
}

import 'package:material_ui/material_ui.dart';

import '../widgets/fee_list.dart';
import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart' show SpaceBody;
import 'receipt_page.dart';
import 'school_levels_page.dart' show SoonBadge;

const _methods = <(String, String, IconData, Color, List<String>)>[
  (
    'M-Pesa',
    'Confirmer sur le téléphone',
    Icons.phone_android_rounded,
    Nuit.rouge,
    [
      'Tu écris ton numéro M-Pesa.',
      'Ton téléphone te demande ton code secret M-Pesa.',
      'Le reçu arrive dans COLOMBE.',
    ],
  ),
  (
    'Airtel Money',
    'Confirmer sur le téléphone',
    Icons.send_to_mobile_rounded,
    Nuit.rose,
    [
      'Tu écris ton numéro Airtel.',
      'Ton téléphone te demande ton code secret Airtel Money.',
      'Le reçu arrive dans COLOMBE.',
    ],
  ),
  (
    'Orange Money',
    'Confirmer sur le téléphone',
    Icons.smartphone_rounded,
    Nuit.orange,
    [
      'Tu écris ton numéro Orange.',
      'Ton téléphone te demande ton code secret Orange Money.',
      'Le reçu arrive dans COLOMBE.',
    ],
  ),
  (
    'Carte Visa',
    'Page sécurisée du prestataire',
    Icons.credit_card_rounded,
    Nuit.bleu,
    [
      'La page sécurisée du prestataire s’ouvre.',
      'Tu écris ta carte sur cette page. COLOMBE ne la voit jamais.',
      'Le reçu arrive dans COLOMBE.',
    ],
  ),
];

/// Les moyens de paiement. Rien n'est débité tant que le compte marchand n'est pas ouvert.
class PaymentPage extends StatelessWidget {
  const PaymentPage({super.key, this.fee});

  /// Le frais à régler, quand on vient de la liste des frais.
  final FeeState? fee;

  void _explain(
    BuildContext context,
    (String, String, IconData, Color, List<String>) method,
  ) {
    final (name, _, icon, color, steps) = method;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: GlowIcon(icon, color: color, size: 72)),
              const SizedBox(height: 12),
              Center(child: GlowTitle(name, size: 22)),
              const SizedBox(height: 14),
              const Text('Comment ça se passera :'),
              for (final (i, step) in steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('${i + 1}. $step'),
                ),
              const SizedBox(height: 16),
              const Text(
                'Pas encore ouvert : aucun argent ne peut être débité. En attendant, paie à l’école, et la direction enregistre ton paiement.',
                style: TextStyle(color: Nuit.attention),
              ),
              const SizedBox(height: 16),
              EnvolButton(
                label: 'J’ai compris',
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fee = this.fee;
    return Scaffold(
      appBar: AppBar(title: const GlowTitle('Paiement')),
      body: SpaceBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: Nuit.carte,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: const Color(0x59FFFFFF)),
              ),
              child: OnColor(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.account_balance_wallet_rounded, size: 40),
                    const SizedBox(height: 14),
                    if (fee == null) ...[
                      const Text(
                        'Payer l’école depuis ton téléphone',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Tes frais apparaissent dans École dès que la direction les crée.',
                      ),
                    ] else ...[
                      Text(fee.fee['title'].toString()),
                      FittedBox(
                        child: Text(
                          money(fee.left, fee.fee['currency']),
                          style: const TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Text('À payer avant le ${feeDay(fee.fee['due_on'])}'),
                    ],
                  ],
                ),
              ),
            ),
            if (fee != null && fee.payments.isNotEmpty)
              GlowRow(
                icon: Icons.receipt_long_rounded,
                color: Nuit.vert,
                title: 'Mes reçus',
                subtitle: 'Déjà payé : ${money(fee.paid, fee.fee['currency'])}',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ReceiptPage(state: fee)),
                ),
              ),
            const SizedBox(height: 18),
            const GlowTitle('Choisis ton moyen de paiement', size: 19),
            const SizedBox(height: 6),
            for (final method in _methods)
              GlowRow(
                icon: method.$3,
                color: method.$4,
                title: method.$1,
                subtitle: method.$2,
                trailing: const SoonBadge(),
                onTap: () => _explain(context, method),
              ),
            const SizedBox(height: 10),
            const Row(
              children: [
                Icon(Icons.lock_rounded, size: 18, color: Nuit.soft),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ne donne jamais ton code secret dans une discussion. COLOMBE ne te le demandera pas.',
                    style: TextStyle(fontSize: 12, color: Nuit.soft),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

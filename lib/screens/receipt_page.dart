import '../ui.dart';

import '../services/workshop.dart';
import '../utils/ui_helpers.dart';
import '../widgets/fee_list.dart';
import '../widgets/nuit.dart';
import '../widgets/qr_code.dart';
import '../widgets/school_spaces.dart';

/// Reçu des paiements que la direction a enregistrés pour un frais.
class ReceiptPage extends StatelessWidget {
  const ReceiptPage({super.key, required this.state});
  final FeeState state;

  /// Le code que l'on montre à l'école ou à un contrôle.
  static Future<void> _check(BuildContext context, String id) async {
    String? code;
    try {
      code = (await Workshop.seals('receipt', [id]))[id];
    } catch (_) {
      // Sans Internet, le reçu se lit mais ne se contrôle pas.
    }
    if (!context.mounted) return;
    if (code == null) {
      showMsg(context, 'Code indisponible. Vérifiez Internet.', isError: true);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reçu vérifiable'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              QrCode(data: '$checkAddress$code', size: 180),
              const SizedBox(height: 12),
              SelectableText(shownSeal(code!), textAlign: TextAlign.center),
              const SizedBox(height: 10),
              const Text(
                'En scannant ce code, on voit sur colombeapp.com l’école, le montant et la date. Le nom est raccourci.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Nuit.soft, fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = state.fee['currency'];
    return SpacePage(
      title: 'Reçu',
      child: Column(
        children: [
          const SizedBox(height: 6),
          const GlowIcon(
            Icons.receipt_long_rounded,
            color: Nuit.vert,
            size: 76,
          ),
          const SizedBox(height: 12),
          Text(
            money(state.paid, currency),
            style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w900),
          ),
          Text(state.fee['title'].toString(), textAlign: TextAlign.center),
          Text(
            state.left <= 0
                ? 'Tout est payé'
                : 'Reste ${money(state.left, currency)}',
            style: TextStyle(
              color: state.left <= 0 ? Nuit.bon : Nuit.attention,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          for (final p in state.payments)
            GlowRow(
              icon: Icons.check_circle_rounded,
              color: Nuit.vert,
              title: money(num.parse(p['amount'].toString()), currency),
              subtitle:
                  '${feeDay(p['recorded_at'])} · ${const {'cash': 'Espèces', 'mobile': 'Mobile money', 'bank': 'Banque'}[p['method']] ?? 'Autre'} · N° ${p['id'].toString().split('-').first.toUpperCase()}',
              trailing: const Icon(Icons.qr_code_rounded),
              onTap: () => _check(context, p['id'].toString()),
            ),
          const SizedBox(height: 8),
          const Text(
            'Paiements enregistrés par la direction de l’école.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Nuit.soft),
          ),
        ],
      ),
    );
  }
}

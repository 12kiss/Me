import 'package:material_ui/material_ui.dart';

import '../widgets/fee_list.dart';
import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';

/// Reçu des paiements que la direction a enregistrés pour un frais.
class ReceiptPage extends StatelessWidget {
  const ReceiptPage({super.key, required this.state});
  final FeeState state;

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
              color: state.left <= 0
                  ? const Color(0xFF34E58A)
                  : const Color(0xFFFFD48A),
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

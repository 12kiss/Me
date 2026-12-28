import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

typedef PayWay = ({String id, String name, List<String> prefixes});

/// Payer le tarif de l'école. Le serveur parle au prestataire ; l'appareil ne
/// voit ni la clé, ni le code secret, ni le numéro de la carte.
class PlanPayments {
  const PlanPayments();

  static const List<PayWay> ways = [
    (id: 'mpesa', name: 'M-Pesa', prefixes: ['81', '82', '83']),
    (id: 'airtel_money', name: 'Airtel Money', prefixes: ['97', '98', '99']),
    (
      id: 'orange_money',
      name: 'Orange Money',
      prefixes: ['80', '84', '85', '89'],
    ),
    (id: 'card', name: 'Carte Visa', prefixes: []),
  ];

  /// « 0812345678 », « +243 81 234 56 78 » : le même numéro. Null s'il ne va
  /// pas avec ce moyen de paiement.
  static String? phone(String text, PayWay way) {
    var digits = text.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00243')) digits = digits.substring(5);
    if (digits.startsWith('243')) digits = digits.substring(3);
    if (digits.startsWith('0')) digits = digits.substring(1);
    return digits.length == 9 && way.prefixes.contains(digits.substring(0, 2))
        ? '243$digits'
        : null;
  }

  Future<Map<String, dynamic>> _call(Map<String, Object?> body) async =>
      Map<String, dynamic>.from(
        (await supabase.functions.invoke('colombe-paiement', body: body)).data
            as Map,
      );

  Future<bool> open() async =>
      (await _call({'action': 'status'}))['open'] == true;

  Future<List<Map<String, dynamic>>> plans() async => supabase
      .from('school_plans')
      .select()
      .eq('enabled', true)
      .order('amount_minor', ascending: true);

  Future<Map<String, dynamic>?> subscription(String school) => supabase
      .from('school_subscriptions')
      .select('status, valid_until, plan_id')
      .eq('school_id', school)
      .maybeSingle();

  /// Rend le paiement, et l'adresse à ouvrir pour une carte.
  Future<({String id, String? url})> start(
    String school,
    String plan,
    PayWay way,
    String? number,
  ) async {
    final id =
        '${await supabase.rpc('colombe_request_payment', params: {'p_school': school, 'p_plan': plan, 'p_provider': way.id})}';
    final reply = await _call({
      'action': 'start',
      'payment_id': id,
      'phone': number,
    });
    return (id: id, url: reply['url'] as String?);
  }

  /// pending, confirmed, failed ou review.
  Future<String> check(String id) async =>
      '${(await _call({'action': 'check', 'payment_id': id}))['status']}';

  static String explain(Object error) {
    final code = error is FunctionException && error.details is Map
        ? '${(error.details as Map)['error']}'
        : '';
    return switch (code) {
      'not_configured' => 'Le paiement en ligne n’est pas encore ouvert.',
      'phone_invalid' => 'Ce numéro ne va pas avec ce moyen de paiement.',
      'currency_not_supported' =>
        'Ce tarif doit être en dollars ou en francs congolais.',
      _ => 'Le paiement n’a pas démarré. Rien n’a été débité. Réessaie.',
    };
  }
}

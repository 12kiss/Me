import '../config/supabase_config.dart';
import 'campus.dart';

const currencies = {
  'USD': 'Dollar américain (USD)',
  'CDF': 'Franc congolais (CDF)',
  'EUR': 'Euro (EUR)',
  'XAF': 'Franc CFA (XAF)',
  'XOF': 'Franc CFA Ouest (XOF)',
  'BIF': 'Franc burundais (BIF)',
  'RWF': 'Franc rwandais (RWF)',
  'ZAR': 'Rand (ZAR)',
};

const payMethods = {
  'cash': 'Espèces',
  'mobile': 'Mobile money',
  'bank': 'Banque',
  'other': 'Autre',
};

String feeError(Object error) {
  final text = error.toString();
  for (final (code, words) in const [
    ('payment_too_high', 'Ce montant dépasse ce qui reste à payer.'),
    ('payment_invalid', 'Vérifiez le montant et l’élève.'),
    ('discount_invalid', 'La réduction dépasse ce que l’élève doit encore.'),
    ('cash_invalid', 'Vérifiez le nom, le montant et la date.'),
    ('fee_invalid', 'Vérifiez le nom, le montant et la date.'),
    ('fee_has_payments', 'Annulez d’abord les paiements de ce frais.'),
    (
      'Forbidden',
      'La double vérification a expiré ou vous n’avez pas ce droit.',
    ),
  ]) {
    if (text.contains(code)) return words;
  }
  return 'Action impossible. Vérifiez la connexion et réessayez.';
}

/// L'argent de l'école. COLOMBE note ; l'argent ne passe pas par l'application.
class Finance {
  const Finance(this.school);
  final String school;

  Future<dynamic> _call(String name, Map<String, dynamic> params) =>
      supabase.rpc(name, params: params);

  Future<Line> overview(String from, String to) async => Line.from(
    await _call('colombe_finance', {
      'p_school': school,
      'p_from': from,
      'p_to': to,
    }),
  );

  /// Un frais, cinquante élèves à la fois.
  Future<Line> book(
    String fee, {
    String query = '',
    String state = 'all',
    int offset = 0,
  }) async => Line.from(
    await _call('colombe_fee_book', {
      'p_fee': fee,
      'p_query': query,
      'p_state': state,
      'p_offset': offset,
    }),
  );

  Future<void> pay(
    String id,
    String fee,
    String student,
    num amount,
    String method,
  ) => _call('colombe_record_fee_payment', {
    'p_id': id,
    'p_fee': fee,
    'p_student': student,
    'p_amount': amount,
    'p_method': method,
  });

  Future<void> cancelPayment(String id) =>
      _call('colombe_cancel_fee_payment', {'p_id': id});

  Future<void> cancelFee(String id) =>
      _call('colombe_cancel_fee', {'p_id': id});

  Future<void> discount(String fee, String student, num amount, String why) =>
      _call('colombe_set_discount', {
        'p_fee': fee,
        'p_student': student,
        'p_amount': amount,
        'p_reason': why,
      });

  Future<Line> late(String? klass, int offset) async => Line.from(
    await _call('colombe_fee_late', {
      'p_school': school,
      'p_class': klass,
      'p_offset': offset,
    }),
  );

  Future<int> remind({String? klass, String? student}) async => (await _call(
    'colombe_remind_late',
    {'p_school': school, 'p_class': klass, 'p_student': student},
  ) as num).toInt();

  Future<void> saveCash(Line values) =>
      _call('colombe_save_cash', {'p_school': school, ...values});

  Future<void> cancelCash(String id) =>
      _call('colombe_cancel_cash', {'p_id': id});

  Future<List<Line>> salaries(String month) async => List<Line>.from(
    await _call('colombe_salaries', {'p_school': school, 'p_month': month}),
  );

  Future<void> setSalary(String user, num amount, String currency) =>
      _call('colombe_set_salary', {
        'p_school': school,
        'p_user': user,
        'p_amount': amount,
        'p_currency': currency,
      });

  Future<Line> stats() async =>
      Line.from(await _call('colombe_school_stats', {'p_school': school}));
}

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Un numéro que j'ai enregistré, et la ou les personnes qui l'ont donné à COLOMBE.
class PhoneContact {
  const PhoneContact({
    required this.name,
    required this.phone,
    this.people = const [],
  });
  factory PhoneContact.fromMap(Map<String, dynamic> row) => PhoneContact(
    name: row['name'].toString(),
    phone: row['phone'].toString(),
    people: [
      for (final person in row['people'] as List? ?? const [])
        Map<String, dynamic>.from(person as Map),
    ],
  );
  final String name, phone;
  final List<Map<String, dynamic>> people;
}

class PhoneService {
  /// « 0812 345 678 » et « +243 812 345 678 » deviennent le même numéro.
  /// Renvoie null si ce n'est pas un numéro.
  static String? normalize(String raw, String dialCode) {
    var text = raw.replaceAll(RegExp(r'[\s.\-()/\u00A0]'), '');
    if (text.startsWith('00')) text = '+${text.substring(2)}';
    if (!text.startsWith('+')) {
      final code = dialCode.replaceAll('+', '');
      if (text.startsWith(code) && text.length > code.length + 7) {
        text = '+$text';
      } else {
        text = '+$code${text.replaceFirst(RegExp('^0+'), '')}';
      }
    }
    return RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(text) ? text : null;
  }

  static Future<List<Map<String, dynamic>>> countries() async => [
    for (final row
        in await supabase
            .from('countries')
            .select('code, name, dial_code')
            .order('name'))
      if (row['dial_code'] != null) row,
  ];

  static Future<String?> mine() async =>
      (await supabase.rpc('colombe_my_phone')) as String?;

  static Future<void> setMine(String? phone) =>
      supabase.rpc('colombe_set_phone', params: {'p_phone': phone});

  static Future<List<PhoneContact>> contacts() async => [
    for (final row in await supabase.rpc('colombe_phone_contacts') as List)
      PhoneContact.fromMap(Map<String, dynamic>.from(row as Map)),
  ];

  static Future<PhoneContact> save(String name, String phone) async =>
      PhoneContact.fromMap(
        Map<String, dynamic>.from(
          await supabase.rpc(
            'colombe_save_phone_contact',
            params: {'p_name': name, 'p_phone': phone},
          ) as Map,
        ),
      );

  static Future<void> remove(String phone) =>
      supabase.rpc('colombe_remove_phone_contact', params: {'p_phone': phone});

  static String friendlyError(Object error) {
    final text = error is PostgrestException ? error.message : '$error';
    if (text.contains('phone_invalid')) return 'Ce numéro n’est pas correct.';
    if (text.contains('phone_mine')) return 'C’est votre propre numéro.';
    if (text.contains('phone_taken')) {
      return 'Ce numéro appartient déjà à un autre compte.';
    }
    if (text.contains('phone_limit')) {
      return 'Trop de numéros aujourd’hui. Réessayez demain.';
    }
    if (text.contains('name_invalid')) return 'Écrivez un nom.';
    return 'Action impossible. Vérifiez votre connexion.';
  }
}

import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'campus.dart';
import 'every_row.dart';

/// Les rôles d'une école, comme on les dit.
const memberRoles = {
  'admin': 'Direction',
  'prefect': 'Préfet des études',
  'teacher': 'Enseignant',
  'secretary': 'Secrétaire',
  'cashier': 'Caissier',
  'supervisor': 'Surveillant',
  'student': 'Élève',
  'parent': 'Parent',
  'former': 'Parti',
};

/// Ceux que la direction peut donner à un membre du personnel.
const staffRoles = [
  'admin',
  'prefect',
  'teacher',
  'secretary',
  'cashier',
  'supervisor',
];

String registryError(Object error) {
  final text = error.toString();
  for (final (code, words) in const [
    ('number_taken', 'Ce matricule est déjà donné à un autre élève.'),
    ('pupil_exists', 'Un élève porte déjà ce nom dans cette classe.'),
    ('name_invalid', 'Écrivez un nom de 2 à 120 lettres.'),
    ('last_admin', 'Nommez d’abord une autre personne à la direction.'),
    ('already_member', 'Ce compte a déjà une place dans cette école.'),
    ('already_linked', 'Vous suivez déjà cet enfant.'),
    ('student_cannot', 'Un élève ne peut pas être parent dans son école.'),
    ('too_many_parents', 'Quatre personnes suivent déjà cet enfant.'),
    ('code_unknown', 'Ce code n’existe pas. Vérifiez chaque lettre.'),
    ('phone_limit', 'Trop d’essais aujourd’hui. Réessayez demain.'),
    ('request_exists', 'Votre demande attend déjà une réponse.'),
    ('national_invalid', 'Le numéro national a 3 à 39 lettres ou chiffres.'),
    ('national_taken', 'Un autre élève a déjà ce numéro national.'),
    ('role_invalid', 'Ce rôle ne peut pas être donné à cette personne.'),
    ('school_invalid', 'Vérifiez le nom et la longueur des textes.'),
    ('pupils_invalid', 'La liste doit contenir de 1 à 300 élèves.'),
    ('22007', 'Une date n’est pas juste.'),
    ('22008', 'Une date n’est pas juste.'),
  ]) {
    if (text.contains(code)) return words;
  }
  return campusError(error);
}

final _date = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$');

/// Une liste collée depuis Excel, WhatsApp ou un cahier : un élève par ligne.
/// Le nom d'abord ; sexe (M ou F), date et matricule dans n'importe quel ordre.
({List<Line> rows, List<String> wrong}) readPupils(String text) {
  final rows = <Line>[], wrong = <String>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim().replaceFirst(RegExp(r'^\d{1,3}[.)\t ]+'), '');
    if (line.isEmpty) continue;
    final row = <String, dynamic>{}, name = <String>[];
    var good = true;
    for (final cell in line.split(RegExp(r'[\t;,]')).map((c) => c.trim())) {
      final date = _date.firstMatch(cell);
      if (cell.isEmpty) {
        continue;
      } else if (RegExp(r'^[MFmf]$').hasMatch(cell)) {
        row['sex'] = cell.toUpperCase();
      } else if (date != null) {
        final d = int.parse(date[1]!), m = int.parse(date[2]!);
        final day = DateTime(int.parse(date[3]!), m, d);
        good = good && day.day == d && day.month == m;
        row['born_on'] = day.toIso8601String().substring(0, 10);
      } else if (RegExp(r'\d').hasMatch(cell)) {
        good = good && RegExp(r'^[A-Za-z0-9/_.-]{1,30}$').hasMatch(cell);
        row['number'] = cell;
      } else {
        name.add(cell);
      }
    }
    row['name'] = name.join(' ');
    if (good && name.isNotEmpty && row['name'].toString().length >= 2) {
      rows.add(row);
    } else {
      wrong.add(line);
    }
  }
  return (rows: rows, wrong: wrong);
}

/// ABCDEFGHJK s'écrit « ABCDE-FGHJK » : plus facile à lire et à recopier.
String shownCode(Object? code) {
  final text = code?.toString() ?? '';
  return text.length == 10
      ? '${text.substring(0, 5)}-${text.substring(5)}'
      : text;
}

/// Le registre de l'école : qui est là, dans quelle classe, avec quel rôle.
class Registry {
  const Registry(this.school);
  final String school;

  Future<Line> people() async => Line.from(
    await supabase.rpc('colombe_school_people', params: {'p_school': school})
        as Map,
  );

  Future<List<Line>> classes() async => List<Line>.from(
    await supabase
        .from('school_classes')
        .select('id, name, year_id, school_years(starts_on, ends_on)')
        .eq('school_id', school)
        .order('name'),
  );

  Future<Line> add(String klass, List<Line> rows) async => Line.from(
    await supabase.rpc(
      'colombe_add_pupils',
      params: {'p_class': klass, 'p_rows': rows},
    ) as Map,
  );

  /// Une grande école colle sa liste entière : trois cents élèves à la fois.
  Future<Line> addAll(String klass, List<Line> rows) async {
    var added = 0;
    final already = <Object?>[];
    for (final some in packs(rows, 300)) {
      final done = await add(klass, some);
      added += (done['added'] as num).toInt();
      already.addAll(done['already'] as List);
    }
    return {'added': added, 'already': already};
  }

  Future<void> save(String user, Map<String, String> data) async {
    await supabase.rpc(
      'colombe_save_pupil',
      params: {
        'p_school': school,
        'p_user': user,
        'p_name': data['name'],
        'p_number': data['number'],
        'p_sex': data['sex'],
        'p_born': data['born']!.isEmpty ? null : data['born'],
      },
    );
    if (data['national'] case final number?) {
      await supabase.rpc(
        'colombe_set_national',
        params: {'p_school': school, 'p_user': user, 'p_number': number},
      );
    }
  }

  Future<void> move(String user, String? from, String? to) => supabase.rpc(
    'colombe_move_pupil',
    params: {'p_school': school, 'p_user': user, 'p_from': from, 'p_to': to},
  );

  Future<void> leave(String user, String reason) => supabase.rpc(
    'colombe_leave_school',
    params: {'p_school': school, 'p_user': user, 'p_reason': reason},
  );

  Future<void> setRole(String user, String role) => supabase.rpc(
    'colombe_set_role',
    params: {'p_school': school, 'p_user': user, 'p_role': role},
  );

  Future<List<Line>> codes(List<String> users, {bool renew = false}) async =>
      List<Line>.from(
        await supabase.rpc(
          'colombe_pupil_codes',
          params: {'p_school': school, 'p_users': users, 'p_renew': renew},
        ) as List,
      );

  /// L'élève prend sa fiche, ou le parent suit son enfant.
  static Future<Line> useCode(String code, String relation) async {
    final found = Line.from(
      await supabase.rpc(
        'colombe_use_code',
        params: {'p_code': code, 'p_relation': relation},
      ) as Map,
    );
    if (found['error'] != null) throw Exception(found['error']);
    return found;
  }

  Future<Line> identity() async =>
      await supabase.from('schools').select().eq('id', school).single();

  Future<void> saveIdentity(Map<String, String> data) => supabase.rpc(
    'colombe_save_school',
    params: {
      'p_school': school,
      for (final e in data.entries) 'p_${e.key}': e.value,
    },
  );

  static const _brand = 'school-brand';
  static final _images = <String, Uint8List>{};

  /// Le logo se voit par tous ; le cachet, par la direction seule.
  static Future<Uint8List?> image(Object? path) async {
    if (path == null) return null;
    try {
      return _images['$path'] ??= await supabase.storage
          .from(_brand)
          .download('$path');
    } catch (_) {
      return null;
    }
  }

  Future<void> setImage(String kind, Uint8List bytes) async {
    final png = bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final path =
        '$school/$kind-${DateTime.now().millisecondsSinceEpoch}.${png ? 'png' : 'jpg'}';
    final storage = supabase.storage.from(_brand);
    await storage.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: png ? 'image/png' : 'image/jpeg'),
    );
    final Object? old;
    try {
      old = await supabase.rpc(
        'colombe_school_brand',
        params: {'p_school': school, 'p_kind': kind, 'p_path': path},
      );
    } catch (_) {
      await storage.remove([path]);
      rethrow;
    }
    if (old is String) {
      try {
        await storage.remove([old]);
      } catch (_) {
        // L'ancienne image ne sert plus : elle ne gêne personne.
      }
    }
  }
}

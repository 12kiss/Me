import 'package:flutter/foundation.dart';

import '../config/supabase_config.dart';
import 'calendar.dart';

typedef CommunityGroup = ({
  String id,
  String title,
  bool open,
  bool joined,
  int members,
});

typedef CommunityEvent = ({
  String id,
  String title,
  String place,
  String details,
  DateTime at,
  int yes,
  int maybe,
  String? mine,
});

class Community {
  const Community({
    required this.id,
    required this.name,
    this.about = '',
    this.rules = '',
    this.emoji = '🕊️',
    this.color = 0,
    this.approval = true,
    this.school,
    this.announce = '',
    this.role = 'member',
    this.members = 0,
    this.code,
    this.requests = 0,
    this.groups = const [],
    this.events = const [],
  });

  factory Community.fromMap(Map<dynamic, dynamic> row) => Community(
    id: row['id'].toString(),
    name: row['name'].toString(),
    about: row['about']?.toString() ?? '',
    rules: row['rules']?.toString() ?? '',
    emoji: row['emoji']?.toString() ?? '🕊️',
    color: (row['color'] as num?)?.toInt() ?? 0,
    approval: row['approval'] != false,
    school: row['school']?.toString(),
    announce: row['announce']?.toString() ?? '',
    role: row['role']?.toString() ?? 'member',
    members: (row['members'] as num?)?.toInt() ?? 0,
    code: row['code']?.toString(),
    requests: (row['requests'] as num?)?.toInt() ?? 0,
    groups: [
      for (final g in (row['groups'] as List?) ?? const [])
        (
          id: g['id'].toString(),
          title: g['title'].toString(),
          open: g['open'] == true,
          joined: g['joined'] == true,
          members: (g['members'] as num?)?.toInt() ?? 0,
        ),
    ],
    events: [
      for (final e in (row['events'] as List?) ?? const [])
        (
          id: e['id'].toString(),
          title: e['title'].toString(),
          place: e['place']?.toString() ?? '',
          details: e['details']?.toString() ?? '',
          at: DateTime.parse(e['starts_at'].toString()).toLocal(),
          yes: (e['yes'] as num?)?.toInt() ?? 0,
          maybe: (e['maybe'] as num?)?.toInt() ?? 0,
          mine: e['mine']?.toString(),
        ),
    ],
  );

  final String id, name, about, rules, emoji, announce, role;
  final int color, members, requests;
  final bool approval;
  final String? school, code;
  final List<CommunityGroup> groups;
  final List<CommunityEvent> events;

  bool get owner => role == 'owner';
  bool get admin => role != 'member';

  /// « ABCDE-FGHJK » : plus facile à lire et à dicter.
  String get codeText =>
      code == null ? '' : '${code!.substring(0, 5)}-${code!.substring(5)}';
}

/// Ce qu'on voit avant d'entrer, avec un code.
typedef CommunityLook = ({
  Community community,
  bool joined,
  bool allowed,
  bool waiting,
});

/// Les communautés de la personne. Remplaçable dans les essais.
class CommunityService {
  const CommunityService();

  /// La dernière lecture, partagée avec l'accueil et les discussions.
  static final mine = ValueNotifier<List<Community>>(const []);

  static Community? byAnnounce(String conversation) =>
      mine.value.where((c) => c.announce == conversation).firstOrNull;

  Future<List<Community>> load() async {
    final rows = await supabase.rpc('colombe_communities') as List;
    return mine.value = [for (final row in rows) Community.fromMap(row as Map)];
  }

  Future<T> _call<T>(String name, Map<String, dynamic> params) async =>
      await supabase.rpc('colombe_community_$name', params: params) as T;

  Future<String> create(Community c, {String? school}) =>
      _call<String>('create', {
        'p_name': c.name,
        'p_about': c.about,
        'p_emoji': c.emoji,
        'p_color': c.color,
        'p_school': school,
      });

  Future<void> update(Community c) => _call<void>('update', {
    'p_community': c.id,
    'p_name': c.name,
    'p_about': c.about,
    'p_rules': c.rules,
    'p_emoji': c.emoji,
    'p_color': c.color,
    'p_approval': c.approval,
  });

  Future<bool> findable(String id) =>
      _call<bool>('is_findable', {'p_community': id});

  /// La montrer, ou non, dans la barre de recherche.
  Future<void> setFindable(String id, bool on) =>
      _call<void>('findable', {'p_community': id, 'p_on': on});

  Future<CommunityLook?> look(String code) async {
    final row = await _call<Map<dynamic, dynamic>?>('look', {'p_code': code});
    return row == null
        ? null
        : (
            community: Community.fromMap(row),
            joined: row['joined'] == true,
            allowed: row['allowed'] == true,
            waiting: row['waiting'] == true,
          );
  }

  Future<String> join(String code) => _call<String>('join', {'p_code': code});

  Future<
    ({List<Map<String, dynamic>> members, List<Map<String, dynamic>> asks})
  >
  people(String id) async {
    final row = await _call<Map<dynamic, dynamic>>('people', {
      'p_community': id,
    });
    List<Map<String, dynamic>> list(String key) => [
      for (final p in row[key] as List) Map<String, dynamic>.from(p as Map),
    ];
    return (members: list('members'), asks: list('requests'));
  }

  Future<void> answer(String id, String user, bool accept) => _call<void>(
    'answer',
    {'p_community': id, 'p_user': user, 'p_accept': accept},
  );

  Future<int> add(String id, List<String> users) =>
      _call<int>('add', {'p_community': id, 'p_users': users});

  /// [role] : owner, admin, member, ou remove pour faire sortir.
  Future<void> setRole(String id, String user, String role) => _call<void>(
    'set_role',
    {'p_community': id, 'p_user': user, 'p_role': role},
  );

  Future<void> leave(String id) => _call<void>('leave', {'p_community': id});
  Future<void> delete(String id) => _call<void>('delete', {'p_community': id});
  Future<String> newCode(String id) =>
      _call<String>('new_code', {'p_community': id});

  Future<String> addGroup(String id, String title, bool open) => _call<String>(
    'group',
    {'p_community': id, 'p_title': title, 'p_open': open},
  );

  Future<void> linkGroup(String id, String conversation, bool open) =>
      _call<void>('link', {
        'p_community': id,
        'p_conversation': conversation,
        'p_open': open,
      });

  Future<void> unlinkGroup(String conversation) =>
      _call<void>('unlink', {'p_conversation': conversation});

  Future<void> enterGroup(String conversation) =>
      _call<void>('enter', {'p_conversation': conversation});

  /// Les groupes dont je suis responsable, pour en rattacher un.
  Future<List<({String id, String title})>> myGroups() async {
    final user = supabase.auth.currentUser!.id;
    final rows = await supabase
        .from('conversation_members')
        .select('conversation_id, conversations!inner(title, kind)')
        .eq('user_id', user)
        .eq('role', 'admin')
        .eq('conversations.kind', 'group');
    return [
      for (final row in rows)
        (
          id: row['conversation_id'].toString(),
          title: (row['conversations'] as Map)['title'].toString(),
        ),
    ];
  }

  /// Les écoles où j'enseigne ou que je dirige.
  Future<Map<String, String>> mySchools() async {
    final user = supabase.auth.currentUser!.id;
    final rows = await supabase
        .from('school_memberships')
        .select('school_id, schools!inner(name)')
        .eq('user_id', user)
        .inFilter('role', ['admin', 'teacher']);
    return {
      for (final row in rows)
        row['school_id'].toString(): (row['schools'] as Map)['name'].toString(),
    };
  }

  Future<void> addEvent(
    String id, {
    required String title,
    required String place,
    required String details,
    required DateTime at,
  }) async {
    await _call<String>('event', {
      'p_community': id,
      'p_title': title,
      'p_place': place,
      'p_details': details,
      'p_starts_at': at.toUtc().toIso8601String(),
    });
    CalendarService.changes.value++;
  }

  Future<void> going(String event, String answer) async {
    await _call<void>('going', {'p_event': event, 'p_answer': answer});
    CalendarService.changes.value++;
  }

  Future<void> removeEvent(String event) async {
    await _call<void>('event_remove', {'p_event': event});
    CalendarService.changes.value++;
  }

  static String friendly(Object error) {
    final text = '$error';
    for (final (code, words) in const [
      (
        'community_pupil',
        'Un élève entre seulement dans une communauté de son école, et ne la dirige pas.',
      ),
      ('community_full', 'Cette communauté est pleine : 1 000 personnes.'),
      ('group_full', 'Ce groupe est plein : 256 personnes.'),
      ('group_taken', 'Ce groupe est déjà dans une communauté.'),
      ('group_title_invalid', 'Choisissez un nom de 2 à 60 caractères.'),
      ('too_many', 'Tu as atteint la limite.'),
      ('event_date', 'Choisis une date à venir, dans l’année.'),
      ('community_forbidden', 'Vous n’avez pas ce droit.'),
    ]) {
      if (text.contains(code)) return words;
    }
    return 'Action impossible. Vérifie la connexion.';
  }
}

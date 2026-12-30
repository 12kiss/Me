import 'dart:async';

import '../ui.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/calendar.dart';
import '../services/every_row.dart';
import '../services/finance.dart';
import '../services/campus.dart';
import '../services/grades.dart';
import '../services/live.dart';
import '../services/notice_service.dart';
import '../widgets/fee_list.dart';
import '../widgets/nuit.dart';
import '../widgets/offline_note.dart';
import '../widgets/school_form.dart';
import '../widgets/school_orbit.dart';
import '../widgets/school_spaces.dart';
import '../widgets/school_strip.dart';
import '../widgets/student_life.dart';
import 'ai_assistant_page.dart';
import '../widgets/parent_overview.dart';
import '../services/registry.dart';
import '../services/report_pdf.dart';
import '../services/school_offline.dart';
import '../services/school_photos.dart';
import '../services/school_plan.dart';
import '../services/school_work.dart';
import '../services/university.dart';
import '../services/workshop.dart';
import '../widgets/school_photo.dart';
import '../widgets/school_overview.dart';
import 'campus_page.dart';
import 'chat_page.dart';
import 'documents_page.dart';
import 'fee_page.dart';
import 'finance_page.dart';
import 'gradebook_page.dart';
import 'news_page.dart';
import 'notices_page.dart';
import 'calendar_page.dart';
import 'lesson_page.dart';
import 'lesson_plan_page.dart';
import 'marks_page.dart';
import 'results_page.dart';
import 'roll_page.dart';
import 'school_chat_page.dart';
import 'payment_page.dart';
import 'people_page.dart';
import 'plan_payment_page.dart';
import 'quiz_pages.dart';
import 'stats_page.dart';
import 'timetable_page.dart';
import 'university_page.dart';
import 'year_end_page.dart';
import 'platform_console_page.dart';
import 'security_page.dart';
import 'school_directory_page.dart';
import 'school_hours_page.dart';
import 'school_identity_page.dart';
import 'school_levels_page.dart';
import 'school_plan_page.dart';
import 'school_wizard_page.dart';
import 'work_pages.dart';

typedef SchoolRow = Map<String, dynamic>;

String _id(SchoolRow row) => row['id'].toString();
String _label(SchoolRow row) =>
    (row['name'] ?? row['title'] ?? row['display_name'] ?? row['id'])
        .toString();

class SchoolWorkspacePage extends StatefulWidget {
  const SchoolWorkspacePage({super.key});
  @override
  State<SchoolWorkspacePage> createState() => _SchoolWorkspacePageState();
}

class _SchoolWorkspacePageState extends State<SchoolWorkspacePage> {
  bool _loading = true;
  bool _platform = false;

  /// Avec une seule école, on entre directement dedans.
  bool _browse = false;
  String? _error;
  String? _school;
  String _country = '';
  List<SchoolRow> _countries = [];
  String _search = '';
  List<SchoolRow> _schools = [], _memberships = [], _requests = [];
  List<SchoolRow> _children = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final uid = supabase.auth.currentUser!.id;
      final results = await Future.wait<dynamic>(
        [
          () async => await supabase.from('schools').select().order('name'),
          () async => await supabase
              .from('school_memberships')
              .select()
              .eq('user_id', uid),
          () async => await supabase
              .from('school_membership_requests')
              .select()
              .eq('user_id', uid),
          () async => await supabase.rpc('colombe_platform_status'),
          () async => await supabase
              .from('countries')
              .select('code,name')
              .order('name'),
          () async => await supabase
              .from('school_parent_links')
              .select()
              .eq('parent_id', uid)
              .order('created_at'),
        ].map((call) => call()),
      );
      if (!mounted) return;
      setState(() {
        _schools = List<SchoolRow>.from(results[0] as List);
        _memberships = List<SchoolRow>.from(results[1] as List);
        _requests = List<SchoolRow>.from(results[2] as List);
        _platform = results[3] == true;
        _countries = List<SchoolRow>.from(results[4] as List);
        _children = List<SchoolRow>.from(results[5] as List);
        if (!_countries.any((c) => c['code'] == _country)) _country = '';
        if (!_memberships.any((m) => m['school_id'] == _school)) {
          _school = _memberships.isEmpty
              ? null
              : _memberships.first['school_id'].toString();
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Espace scolaire indisponible. Vérifiez la migration et la connexion.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<dynamic> Function() action) async {
    try {
      await action();
      CalendarService.changes.value++;
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Action impossible : $e')));
      }
    }
  }

  Future<bool> _requestFromDirectory(
    BuildContext context,
    SchoolRow school,
  ) async {
    try {
      final classes = List<SchoolRow>.from(
        await supabase.rpc(
          'colombe_directory_classes',
          params: {'p_school': _id(school)},
        ),
      );
      if (!context.mounted) return false;
      final data = await schoolForm(context, 'Demander une adhésion', [
        SchoolField(
          'class',
          'Classe souhaitée',
          options: {for (final c in classes) _id(c): _label(c)},
          optional: true,
        ),
      ]);
      if (data == null) return false;
      await supabase.rpc(
        'colombe_request_school',
        params: {
          'p_school': _id(school),
          'p_class': data['class']!.isEmpty ? null : data['class'],
        },
      );
      if (mounted) await _load();
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Demande impossible : $e')));
      }
      return false;
    }
  }

  Future<bool> _requestChild(BuildContext context, SchoolRow school) async {
    final data = await schoolForm(context, 'Suivre mon enfant', const [
      SchoolField('name', 'Nom et prénom de l’enfant'),
      SchoolField('class', 'Sa classe (facultatif)', optional: true),
      SchoolField('relation', 'Je suis', options: parentRelations),
    ]);
    if (data == null) return false;
    try {
      await supabase.rpc(
        'colombe_request_child',
        params: {
          'p_school': _id(school),
          'p_child_name': data['name'],
          'p_child_class': data['class'],
          'p_relation': data['relation'],
        },
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Demande envoyée. L’école vérifie votre identité avant de donner l’accès.',
            ),
          ),
        );
      }
      if (mounted) await _load();
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(parentError(e))));
      }
      return false;
    }
  }

  Future<void> _openDirectory() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SchoolDirectoryPage(
          countries: _countries,
          schools: _schools,
          requests: _requests,
          memberships: _memberships,
          onRequest: _requestFromDirectory,
          onChildRequest: _requestChild,
        ),
      ),
    );
    if (mounted) await _load();
  }

  /// Les actions de la direction demandent la double vérification.
  Future<bool> _secured() async {
    bool verified() =>
        supabase.auth.mfa.getAuthenticatorAssuranceLevel().currentLevel ==
        AuthenticatorAssuranceLevels.aal2;
    if (verified()) return true;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SecurityPage()),
    );
    return mounted && verified();
  }

  Future<void> _createSchool() async {
    if (!await _secured() || !mounted) return;
    final uid = supabase.auth.currentUser!.id;
    Map<String, dynamic>? me;
    try {
      me = await supabase
          .from('profiles')
          .select('id,display_name,username,avatar_url,avatar_design')
          .eq('id', uid)
          .maybeSingle();
    } catch (_) {
      // Le nom affiché est secondaire : la création reste possible.
    }
    if (!mounted) return;
    final created = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => SchoolWizardPage(
          countries: _countries,
          me: me ?? {'id': uid, 'display_name': 'Moi'},
          find: (query) async => List<SchoolRow>.from(
            await supabase.rpc(
              'colombe_direction_find',
              params: {'p_query': query},
            ),
          ),
          create: (params) =>
              supabase.rpc('colombe_setup_school', params: params),
        ),
      ),
    );
    if (created == null || !mounted) return;
    _school = created;
    await _load();
  }

  Future<void> _createPlan() async {
    if (!await _secured() || !mounted) return;
    final plan = await Navigator.push<PlanDraft>(
      context,
      MaterialPageRoute(builder: (_) => const SchoolPlanPage()),
    );
    if (plan == null) return;
    await _run(
      () => supabase.rpc(
        'colombe_configure_plan',
        params: {
          'p_name': plan.name,
          'p_currency': plan.currency,
          'p_amount': plan.amountMinor,
          'p_days': plan.days,
          'p_enabled': true,
        },
      ),
    );
  }

  Future<void> _subscription(String school) async {
    if (!await _secured() || !mounted) return;
    final plans = List<SchoolRow>.from(
      await supabase.from('school_plans').select().eq('enabled', true),
    );
    if (!mounted) return;
    final data = await schoolForm(context, 'Gérer l’abonnement', [
      SchoolField(
        'plan',
        'Plan',
        options: {for (final p in plans) _id(p): _label(p)},
        optional: true,
      ),
      const SchoolField(
        'status',
        'État',
        options: {
          'pending': 'En attente',
          'trial': 'Essai',
          'active': 'Actif',
          'expired': 'Expiré',
        },
      ),
      const SchoolField(
        'until',
        'Date de fin',
        optional: true,
        kind: FieldKind.moment,
      ),
    ]);
    if (data == null) return;
    await _run(
      () => supabase.rpc(
        'colombe_set_subscription',
        params: {
          'p_school': school,
          'p_plan': data['plan']!.isEmpty ? null : data['plan'],
          'p_status': data['status'],
          'p_until': data['until']!.isEmpty ? null : data['until'],
        },
      ),
    );
  }

  Widget _heading(String text, IconData icon) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Row(
      children: [
        Icon(icon, size: 21, color: Nuit.aqua),
        const SizedBox(width: 8),
        Expanded(child: GlowTitle(text, size: 19)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final schoolsById = {for (final s in _schools) _id(s): s};
    final active = _memberships
        .where((m) => m['school_id'] == _school)
        .firstOrNull;
    final only = _memberships.length == 1 ? _memberships.first : null;
    if (!_loading &&
        _error == null &&
        !_platform &&
        !_browse &&
        only != null &&
        only['role'] != 'admin') {
      return SchoolConsolePage(
        school: only['school_id'].toString(),
        role: only['role'].toString(),
        name: _label(schoolsById[only['school_id']] ?? only),
        onSchools: () => setState(() => _browse = true),
      );
    }
    final matches = _schools.where(
      (s) =>
          (_country.isEmpty || s['country_code'] == _country) &&
          ('${_label(s)} ${s['country_code']}').toLowerCase().contains(
            _search.toLowerCase(),
          ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Mon école'),
        actions: [
          const NoticeBell(),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? OfflineSchools(onRetry: _load)
          : ListView(
              padding: EdgeInsets.symmetric(
                horizontal: sideRoom(context),
                vertical: 16,
              ),
              children: [
                if (_memberships.isEmpty && _children.isEmpty && !_platform)
                  NoSchoolCard(onJoin: _openDirectory),
                GlowRow(
                  icon: Icons.key_rounded,
                  color: Nuit.orange,
                  title: 'J’ai un code de l’école',
                  subtitle: 'Pour l’élève ou pour ses parents',
                  onTap: () async {
                    if (await askSchoolCode(context)) await _load();
                  },
                ),
                SchoolOrbit(
                  title: 'Choisir un pays et une école',
                  subtitle: 'Maternelle, primaire, secondaire, université',
                  onTap: _openDirectory,
                ),
                const SizedBox(height: 10),
                GlowRow(
                  icon: Icons.stairs_rounded,
                  color: Nuit.violet,
                  title: 'Espaces par niveau',
                  subtitle: 'De la maternelle à l’université',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SchoolLevelsPage()),
                  ),
                ),
                GlowRow(
                  icon: Icons.calendar_month_rounded,
                  color: Nuit.vert,
                  title: 'Calendrier',
                  subtitle: 'Cours, devoirs et tâches privées',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CalendarPage()),
                  ),
                ),
                GlowRow(
                  icon: Icons.auto_awesome_rounded,
                  color: Nuit.cyan,
                  title: 'Comprendre une matière',
                  subtitle: 'Des leçons en écrans, avec des dessins',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LessonPage()),
                  ),
                ),
                const SizedBox(height: 10),
                if (_platform ||
                    _memberships.any((m) => m['role'] == 'admin')) ...[
                  _heading('Direction', Icons.workspace_premium_rounded),
                  GlowGrid(
                    height: 142,
                    children: [
                      GlowTile(
                        icon: Icons.shield_moon_rounded,
                        color: Nuit.vert,
                        title: 'Sécurité',
                        subtitle: 'Double vérification',
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const SecurityPage(),
                            ),
                          );
                          if (mounted) await _load();
                        },
                      ),
                      if (_platform) ...[
                        GlowTile(
                          icon: Icons.add_business_rounded,
                          color: Nuit.cyan,
                          title: 'Créer un établissement',
                          subtitle: 'Classes et matières prêtes',
                          onTap: _createSchool,
                        ),
                        GlowTile(
                          icon: Icons.sell_rounded,
                          color: Nuit.orange,
                          title: 'Créer un tarif',
                          subtitle: 'Prix et durée',
                          onTap: _createPlan,
                        ),
                        GlowTile(
                          icon: Icons.rocket_launch_rounded,
                          color: Nuit.violet,
                          title: 'Console COLOMBE',
                          subtitle: 'Tout piloter en direct',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const PlatformConsolePage(),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 20),
                ],
                if (_memberships.isNotEmpty) ...[
                  _heading('Établissement actif', Icons.domain_rounded),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _school,
                    isExpanded: true,
                    items: [
                      for (final m in _memberships)
                        DropdownMenuItem(
                          value: m['school_id'].toString(),
                          child: Text(_label(schoolsById[m['school_id']] ?? m)),
                        ),
                    ],
                    onChanged: (value) => setState(() => _school = value),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: active == null
                        ? null
                        : () async {
                            if (active['role'] == 'admin' &&
                                !await _secured()) {
                              return;
                            }
                            if (!context.mounted) return;
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => SchoolConsolePage(
                                  school: _school!,
                                  role: active['role'].toString(),
                                  name: _label(schoolsById[_school] ?? active),
                                ),
                              ),
                            );
                            if (mounted) await _load();
                          },
                    icon: const Icon(Icons.school_rounded),
                    label: const Text('Ouvrir mon espace'),
                  ),
                  const SizedBox(height: 24),
                ],
                if (_children.any((c) => c['status'] != 'removed')) ...[
                  _heading('Mes enfants', Icons.family_restroom_rounded),
                  for (final child in _children)
                    if (child['status'] != 'removed')
                      GlowRow(
                        icon: child['status'] == 'accepted'
                            ? Icons.family_restroom_rounded
                            : Icons.hourglass_top_rounded,
                        color: child['status'] == 'accepted'
                            ? Nuit.vert
                            : Nuit.orange,
                        title: child['child_name'].toString(),
                        subtitle:
                            '${_label(schoolsById[child['school_id']] ?? child)} · ${parentLinkStates[child['status']]}',
                        trailing: child['status'] == 'pending'
                            ? TextButton(
                                onPressed: () => _run(
                                  () => supabase.rpc(
                                    'colombe_remove_child_link',
                                    params: {'p_link': _id(child)},
                                  ),
                                ),
                                child: const Text('Annuler'),
                              )
                            : null,
                      ),
                  const SizedBox(height: 16),
                ],
                if (_requests.isNotEmpty) ...[
                  _heading(
                    'Mes demandes d’adhésion',
                    Icons.hourglass_top_rounded,
                  ),
                  for (final request in _requests)
                    GlowRow(
                      icon: switch (request['status']) {
                        'accepted' => Icons.verified_rounded,
                        'refused' => Icons.block_rounded,
                        _ => Icons.hourglass_top_rounded,
                      },
                      color: switch (request['status']) {
                        'accepted' => Nuit.vert,
                        'refused' => Nuit.rouge,
                        _ => Nuit.orange,
                      },
                      title: _label(
                        schoolsById[request['school_id']] ?? request,
                      ),
                      subtitle: switch (request['status']) {
                        'accepted' => 'Validée',
                        'refused' => 'Refusée',
                        _ => 'En attente de validation',
                      },
                    ),
                  const SizedBox(height: 16),
                ],
                _heading(
                  'Rechercher un établissement',
                  Icons.travel_explore_rounded,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _country,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('Choisir un pays')),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Tous les pays'),
                    ),
                    for (final country in _countries)
                      DropdownMenuItem(
                        value: country['code'].toString(),
                        child: Text('${country['name']} · ${country['code']}'),
                      ),
                  ],
                  onChanged: (value) => setState(() => _country = value ?? ''),
                ),
                const SizedBox(height: 10),
                TextField(
                  decoration: InputDecoration(
                    hintText: tr('Nom ou code pays'),
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
                for (final s in matches)
                  GlowRow(
                    icon: Icons.school_rounded,
                    color: Nuit.of(_label(s)),
                    title: _label(s),
                    subtitle: [
                      s['country_code'].toString(),
                      for (final l in (s['levels'] as List?) ?? const [])
                        schoolLevels[l] ?? '',
                    ].join(' · '),
                    trailing: _platform
                        ? IconButton(
                            tooltip: tr('Abonnement'),
                            onPressed: () => _subscription(_id(s)),
                            icon: const Icon(Icons.receipt_long),
                          )
                        : null,
                    onTap: () async {
                      final membership = _memberships.any(
                        (m) => m['school_id'] == _id(s),
                      );
                      final request = _requests
                          .where((r) => r['school_id'] == _id(s))
                          .firstOrNull;
                      if (membership || request?['status'] == 'pending') {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              membership
                                  ? 'Adhésion validée'
                                  : 'Votre demande attend déjà une réponse.',
                            ),
                          ),
                        );
                      } else {
                        final classes = List<SchoolRow>.from(
                          await supabase.rpc(
                            'colombe_directory_classes',
                            params: {'p_school': _id(s)},
                          ),
                        );
                        if (!context.mounted) return;
                        final data = await schoolForm(
                          context,
                          'Demander une adhésion',
                          [
                            SchoolField(
                              'class',
                              'Classe souhaitée',
                              options: {
                                for (final c in classes) _id(c): _label(c),
                              },
                              optional: true,
                            ),
                          ],
                        );
                        if (data != null) {
                          await _run(
                            () => supabase.rpc(
                              'colombe_request_school',
                              params: {
                                'p_school': _id(s),
                                'p_class': data['class']!.isEmpty
                                    ? null
                                    : data['class'],
                              },
                            ),
                          );
                        }
                      }
                    },
                  ),
                if (matches.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Aucun établissement ne correspond à votre recherche.',
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Ouvre directement l'espace d'une école, par exemple depuis une notification.
Future<void> openSchool(BuildContext context, String school) async {
  Map<String, dynamic>? row;
  try {
    row = await supabase
        .from('school_memberships')
        .select('role, schools(name)')
        .eq('school_id', school)
        .eq('user_id', supabase.auth.currentUser!.id)
        .maybeSingle();
  } catch (_) {
    // La page des établissements explique ce qui ne va pas.
  }
  if (!context.mounted) return;
  final verified =
      supabase.auth.mfa.getAuthenticatorAssuranceLevel().currentLevel ==
      AuthenticatorAssuranceLevels.aal2;
  final direct = row != null && (row['role'] != 'admin' || verified);
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => direct
          ? SchoolConsolePage(
              school: school,
              role: row!['role'].toString(),
              name: ((row['schools'] as Map?)?['name'] ?? 'École').toString(),
            )
          : const SchoolWorkspacePage(),
    ),
  );
}

/// Cours, Devoirs, Tableau et Bulletin en raccourci : ouvre directement mon école.
class SchoolShortcut extends StatefulWidget {
  const SchoolShortcut({super.key, required this.view, required this.onSchool});
  final SchoolView view;
  final VoidCallback onSchool;

  @override
  State<SchoolShortcut> createState() => _SchoolShortcutState();
}

class _SchoolShortcutState extends State<SchoolShortcut> {
  late Future<(SchoolRow, String)?> _mine = _find();

  Future<(SchoolRow, String)?> _find() async {
    final user = supabase.auth.currentUser?.id;
    if (user == null) return null;
    final rows = await supabase
        .from('school_memberships')
        .select('school_id, role')
        .eq('user_id', user);
    if (rows.isEmpty) return null;
    final row = rows.firstWhere(
      (r) => r['role'] == 'student' || r['role'] == 'teacher',
      orElse: () => rows.first,
    );
    final school = await supabase
        .from('schools')
        .select('name')
        .eq('id', row['school_id'].toString())
        .maybeSingle();
    return (row, school?['name']?.toString() ?? 'Mon école');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _mine,
    builder: (context, snapshot) {
      final title = switch (widget.view) {
        SchoolView.courses => 'Cours en ligne',
        SchoolView.homework => 'Mes devoirs',
        SchoolView.dashboard => 'Mon tableau de bord',
        SchoolView.report => 'Bulletin',
        SchoolView.attendance => 'Présences',
      };
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        return SpacePage(
          title: title,
          child: GlowRow(
            icon: Icons.cloud_off_rounded,
            color: Nuit.rouge,
            title: 'Chargement impossible',
            subtitle: 'Toucher pour réessayer',
            onTap: () => setState(() => _mine = _find()),
          ),
        );
      }
      final mine = snapshot.data;
      if (mine == null) {
        return SpacePage(
          title: title,
          child: Column(
            children: [
              NoSchoolCard(onJoin: widget.onSchool),
              // Le tableau se montre tout de suite, vide : il se remplit avec l'école.
              if (widget.view == SchoolView.dashboard)
                StudentDashboard(
                  items: const [],
                  submissions: const [],
                  attendance: const [],
                  subjects: const [],
                  now: DateTime.now(),
                  onOpen: (_) => widget.onSchool(),
                ),
            ],
          ),
        );
      }
      final role = mine.$1['role'];
      if (role != 'student' && role != 'teacher') {
        return SpacePage(
          title: title,
          child: GlowRow(
            icon: Icons.school_rounded,
            color: Nuit.orange,
            title: mine.$2,
            subtitle: role == 'parent'
                ? 'Le suivi de ton enfant est dans École'
                : 'L’espace de la direction est dans École',
            onTap: widget.onSchool,
          ),
        );
      }
      return SchoolConsolePage(
        school: mine.$1['school_id'].toString(),
        role: mine.$1['role'].toString(),
        name: mine.$2,
        view: widget.view,
      );
    },
  );
}

class SchoolConsolePage extends StatefulWidget {
  const SchoolConsolePage({
    super.key,
    required this.school,
    required this.role,
    required this.name,
    this.view,
    this.onSchools,
  });
  final String school, role, name;
  final SchoolView? view;

  /// Retour à la liste des écoles, quand cet espace remplace l'onglet École.
  final VoidCallback? onSchools;
  @override
  State<SchoolConsolePage> createState() => _SchoolConsolePageState();
}

class _SchoolConsolePageState extends State<SchoolConsolePage> {
  int _overviewDays = 7;
  final _data = <String, List<SchoolRow>>{};
  final _names = <String, String>{};
  Map<String, String> _photos = const {};

  /// Depuis quand je suis élève ici ; null si je ne le suis pas ou qu'on ne sait pas.
  DateTime? _admitted;
  bool _photoLater = false;
  bool _loading = true;
  String? _error;
  bool get _admin => widget.role == 'admin';
  bool get _teacher => widget.role == 'teacher';
  bool get _parentOnly => widget.role == 'parent';
  List<SchoolRow> get _myChildren => rows('school_parent_links')
      .where(
        (l) =>
            l['parent_id'] == supabase.auth.currentUser?.id &&
            l['status'] == 'accepted',
      )
      .toList();

  /// Préfet, secrétaire, caissier ou surveillant : des outils selon le rôle.
  bool get _office => const {
    'prefect',
    'secretary',
    'cashier',
    'supervisor',
  }.contains(widget.role);
  bool get _registers =>
      _admin || widget.role == 'prefect' || widget.role == 'secretary';
  String get _school => widget.school;
  Registry get _registry => Registry(widget.school);
  SchoolWork get _work => SchoolWork(widget.school);

  /// L'année montrée : celle d'aujourd'hui, sinon la dernière.
  String? _year;
  String? get _shownYear {
    final years = [...rows('school_years')]
      ..sort((a, b) => '${b['starts_on']}'.compareTo('${a['starts_on']}'));
    if (years.any((y) => _id(y) == _year)) return _year;
    final today = isoDay(DateTime.now());
    final now = years.where(
      (y) =>
          '${y['starts_on']}'.compareTo(today) <= 0 &&
          '${y['ends_on']}'.compareTo(today) >= 0,
    );
    return (now.firstOrNull ?? years.firstOrNull)?['id']?.toString();
  }

  /// Les classes de l'année montrée ; les noms des anciennes restent connus.
  List<SchoolRow> get _classes {
    final year = _shownYear;
    return [
      for (final c in rows('school_classes'))
        if (year == null || c['year_id'] == null || c['year_id'] == year) c,
    ];
  }

  Map<String, String> get _classOptions => {
    for (final c in _classes) _id(c): _label(c),
  };

  /// Seulement ce qui touche l'année montrée.
  List<SchoolRow> _ofYear(String table) {
    final ids = {for (final c in _classes) c['id']};
    return [
      for (final r in rows(table))
        if (r['class_id'] == null || ids.contains(r['class_id'])) r,
    ];
  }

  Widget _yearChoice() {
    final years = rows('school_years');
    if (years.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<String>(
        initialValue: _shownYear,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('Année scolaire')),
        items: [
          for (final y in years)
            DropdownMenuItem(value: _id(y), child: Text.user(_label(y))),
        ],
        onChanged: (v) => setState(() => _year = v),
      ),
    );
  }

  void _news([Set<String>? classes]) => _push(
    NewsPage(
      campus: Campus(_school),
      work: _work,
      onItem: _openItem,
      plans: _registers,
      classes: classes,
    ),
  );

  Widget _newsTile() => GlowTile(
    icon: Icons.campaign_rounded,
    color: Nuit.rose,
    title: 'Fil de l’école',
    subtitle: 'Annonces, documents, agenda',
    onTap: _news,
  );

  ({int present, int all})? _presence;
  Future<void> _measure() async {
    try {
      final found = await supabase.rpc(
        'colombe_attendance_rate',
        params: {'p_school': _school, 'p_days': _overviewDays},
      ) as Map;
      if (mounted) {
        setState(
          () => _presence = (
            present: (found['present'] as num).toInt(),
            all: (found['all'] as num).toInt(),
          ),
        );
      }
    } catch (_) {
      // Sans ce chiffre, la vue d'ensemble compte ce qu'elle a reçu.
    }
  }

  /// Cette école est-elle une université ?
  bool _campusLife = false;
  Future<void> _learnLevels() async {
    try {
      final found = await _registry.identity();
      final levels = (found['levels'] as List?) ?? const [];
      if (mounted) setState(() => _campusLife = levels.contains('university'));
    } catch (_) {
      // Sans cette réponse, l'espace reste celui d'une école.
    }
  }

  University get _university => University(_school);
  void _theses() =>
      _push(ThesesPage(university: _university, campus: Campus(_school)));
  Widget _thesesTile() => GlowTile(
    icon: Icons.history_edu_rounded,
    color: Nuit.violet,
    title: widget.role == 'student' ? 'Mon mémoire' : 'Mémoires',
    subtitle: 'Sujet, chapitres, défense',
    onTap: _theses,
  );

  Finance get _finance => Finance(_school);
  SchoolRow? get _yearRow =>
      rows('school_years').where((y) => _id(y) == _shownYear).firstOrNull;

  Widget _financeTile() => GlowTile(
    icon: Icons.account_balance_wallet_rounded,
    color: Nuit.vert,
    title: 'Finances',
    subtitle: _admin ? 'Caisse, retards, salaires' : 'Caisse et retards',
    onTap: () => _push(
      FinancePage(finance: _finance, classes: _classes, year: _yearRow),
    ),
  );

  Widget _statsTile() => GlowTile(
    icon: Icons.insights_rounded,
    color: Nuit.bleu,
    title: 'Statistiques',
    subtitle: 'L’école en chiffres',
    onTap: () => _push(StatsPage(finance: _finance)),
  );

  Widget _documentsTile() => GlowTile(
    icon: Icons.folder_special_rounded,
    color: Nuit.orange,
    title: 'Documents',
    subtitle: 'Cartes, attestations, listes',
    onTap: () => _push(
      DocumentsPage(
        registry: _registry,
        grades: _grades,
        plan: SchoolPlan(_school),
        classes: _classes,
        year: _yearRow == null ? '' : _label(_yearRow!),
        terms: [
          for (final t in rows('school_terms'))
            if (t['year_id'] == _shownYear) t,
        ],
        results: _admin || widget.role == 'prefect',
        university: _campusLife ? _university : null,
        photos: _photos,
      ),
    ),
  );

  Widget _timetableTile(String title) => GlowTile(
    icon: Icons.calendar_view_week_rounded,
    color: Nuit.rouge,
    title: title,
    subtitle: 'Chaque jour de la semaine',
    onTap: _timetable,
  );
  void _timetable() => _push(TimetablePage(plan: SchoolPlan(_school)));

  Widget _yearEndTile() => GlowTile(
    icon: Icons.school_rounded,
    color: Nuit.vert,
    title: 'Fin d’année',
    subtitle: 'Décisions, passage, nouvelle année',
    onTap: () => _push(
      YearEndPage(
        plan: SchoolPlan(_school),
        classes: _classes,
        years: _admin ? rows('school_years') : const [],
      ),
    ),
  );

  /// Un quiz se crée dans mes classes et mes matières seulement.
  Future<void> _newQuiz([SchoolRow? quiz]) async {
    List<SchoolRow> classes = const [];
    await _ask(() async {
      final desk = await _grades.desk();
      classes = [
        for (final c in List<SchoolRow>.from(desk['classes'] as List))
          if ((c['current'] == true || c['id'] == quiz?['class_id']) &&
              (c['subjects'] as List).isNotEmpty)
            c,
      ];
    });
    if (!mounted) return;
    if (classes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Il faut d’abord une classe et une matière.'),
        ),
      );
      return;
    }
    await _push(QuizEditorPage(classes: classes, quiz: quiz));
  }

  Widget _quizTile() => GlowTile(
    icon: Icons.quiz_rounded,
    color: Nuit.violet,
    title: 'Nouveau quiz',
    subtitle: 'Corrigé tout seul',
    onTap: _newQuiz,
  );

  Widget _planTile() => GlowTile(
    icon: Icons.menu_book_rounded,
    color: Nuit.cyan,
    title: 'Fiches de leçon',
    subtitle: 'Préparées avec COLOMBE IA',
    onTap: () => _push(LessonPlansPage(school: widget.name)),
  );

  /// Les enfants que je suis, dans la classe de ce contenu.
  List<SchoolRow> _childrenIn(Object? klass) => [
    for (final l in _myChildren)
      if (rows(
        'school_enrollments',
      ).any((e) => e['user_id'] == l['student_id'] && e['class_id'] == klass))
        {'id': l['student_id'], 'name': _name(l['student_id'])},
  ];

  Widget _decisionOf(Object? student) {
    final found =
        rows('school_decisions')
            .where(
              (d) => d['student_id'] == student && d['published_at'] != null,
            )
            .toList()
          ..sort(
            (a, b) => '${b['published_at']}'.compareTo('${a['published_at']}'),
          );
    return found.isEmpty ? const SizedBox.shrink() : DecisionRow(found.first);
  }

  /// Le registre, quand mon rôle me laisse le lire.
  List<SchoolRow> _people = const [];
  Grades get _grades => Grades(widget.school);

  /// Les notes de l'élève connecté : sa moyenne vient d'elles.
  List<SchoolRow> _marks = const [];
  List<SchoolRow> rows(String table) => _data[table] ?? [];
  Map<String, String> options(String table) => {
    for (final r in rows(table)) _id(r): _label(r),
  };

  @override
  void initState() {
    super.initState();
    _load();
    Live.school.addListener(_changed);
  }

  @override
  void dispose() {
    Live.school.removeListener(_changed);
    super.dispose();
  }

  /// Un cours, une note ou une présence vient de changer : la page se relit seule.
  void _changed() => unawaited(_load(silent: true));

  bool get _staff => _admin || _teacher || _office;

  /// Comment ranger chaque table, pour la lire par morceaux sans rien sauter.
  static const _order = {
    'school_enrollments': ['class_id', 'user_id'],
    'school_memberships': ['user_id'],
    'school_teacher_assignments': ['class_id', 'subject_id', 'user_id'],
    'school_subscriptions': ['school_id'],
    'school_decisions': ['class_id', 'student_id'],
    'school_fee_discounts': ['fee_id', 'student_id'],
    'school_attendance': ['day', 'class_id', 'student_id'],
  };

  /// Les plus récents d'abord : une grande école n'en montre pas plus ici.
  static const _recent = {
    'school_notifications': ('created_at', 300),
    'school_attendance': ('day', 200),
    'school_submissions': ('submitted_at', 5000),
    'school_report_cards': ('validated_at', 5000),
  };

  Future<List<SchoolRow>> _read(String table) {
    // La caisse lit les paiements dans ses propres pages.
    if (_staff &&
        const {'school_fee_payments', 'school_fee_discounts'}.contains(table)) {
      return Future.value(const []);
    }
    final recent = _staff || table == 'school_notifications'
        ? _recent[table]
        : null;
    return everyRow(
      (from, to) {
        var ask = supabase
            .from(table)
            .select()
            .eq('school_id', _school)
            .order(
              recent?.$1 ?? (_order[table] ?? const ['id']).first,
              ascending: recent == null,
            );
        for (final key
            in recent == null
                ? (_order[table] ?? const ['id']).skip(1)
                : (_order[table] ?? const ['id'])) {
          ask = ask.order(key, ascending: true);
        }
        return ask.range(from, to);
      },
      most: recent?.$2 ?? 20000,
      size: recent == null || recent.$2 >= 1000 ? 1000 : recent.$2,
    );
  }

  /// Un membre du personnel peut aussi être parent : ses propres frais.
  Future<void> _loadMyFees() async {
    final ids = [for (final l in _myChildren) '${l['student_id']}'];
    if (!_staff || ids.isEmpty) return;
    for (final table in ['school_fee_payments', 'school_fee_discounts']) {
      final found = await supabase
          .from(table)
          .select()
          .eq('school_id', _school)
          .inFilter('student_id', ids);
      _data[table] = List<SchoolRow>.from(found);
    }
  }

  List<FeeState> _feesFor(String student) => feesOf(
    student,
    fees: rows('school_fees'),
    payments: rows('school_fee_payments'),
    discounts: rows('school_fee_discounts'),
    enrollments: rows('school_enrollments'),
    classRows: rows('school_classes'),
    now: DateTime.now(),
  );

  Future<void> _load({bool silent = false}) async {
    if (mounted && !silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final tables = [
        'school_years',
        'school_terms',
        'school_classes',
        'school_subjects',
        'school_items',
        'school_submissions',
        'school_notifications',
        'school_attendance',
        'school_report_cards',
        'school_enrollments',
        'school_parent_links',
        'school_fees',
        'school_fee_payments',
        'school_fee_discounts',
        'school_decisions',
        if (_registers) 'school_membership_requests',
        if (_admin) ...[
          'school_memberships',
          'school_teacher_assignments',
          'school_payments',
          'school_subscriptions',
        ],
      ];
      final result = await Future.wait([for (final t in tables) _read(t)]);
      if (!mounted) return;
      setState(() {
        _data.clear();
        for (var i = 0; i < tables.length; i++) {
          _data[tables[i]] = List<SchoolRow>.from(result[i]);
        }
      });
      await _loadPhotos();
      await _loadMyFees();
      if (_admin) unawaited(_measure());
      if (_teacher || _admin || _office) {
        unawaited(SchoolOffline.prepare(_school, widget.name));
      }
      unawaited(_learnLevels());
      if (_admin || _teacher || _office) {
        try {
          final found = await _registry.people();
          _people = List<SchoolRow>.from(found['people'] as List);
        } catch (_) {
          // Sans le registre, les noms des comptes restent affichés.
        }
      }
      if (widget.role == 'student') {
        try {
          final marks = await _grades.marks(_me);
          if (mounted) setState(() => _marks = marks);
        } catch (_) {
          // Sans les notes, le reste de l'espace s'ouvre quand même.
        }
      }
      final ids = <String>{
        for (final r in rows('school_enrollments')) r['user_id'].toString(),
        for (final r in rows('school_memberships')) r['user_id'].toString(),
        for (final r in rows('school_membership_requests'))
          r['user_id'].toString(),
        for (final r in rows('school_parent_links')) ...[
          r['parent_id'].toString(),
          if (r['student_id'] != null) r['student_id'].toString(),
        ],
      };
      // Le registre donne déjà les noms de l'école.
      ids.removeAll({for (final p in _people) _id(p)});
      if (ids.isNotEmpty || _people.isNotEmpty) {
        final profiles = <SchoolRow>[];
        for (final some in packs(ids.toList(), 100)) {
          profiles.addAll(
            await supabase
                .from('profiles')
                .select('id,display_name')
                .inFilter('id', some),
          );
        }
        if (mounted) {
          setState(() {
            _names
              ..clear()
              ..addEntries(
                profiles.map(
                  (p) => MapEntry(
                    p['id'].toString(),
                    p['display_name'].toString(),
                  ),
                ),
              );
            // Le registre garde le nom d'une personne dont le compte est effacé.
            for (final r in rows('school_memberships')) {
              final name = r['registry_name']?.toString() ?? '';
              if (name.isNotEmpty) _names[r['user_id'].toString()] = name;
            }
            for (final p in _people) {
              _names[_id(p)] = p['name'].toString();
            }
          });
        }
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() => _error = 'Chargement impossible : $e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _me => supabase.auth.currentUser?.id ?? '';

  Future<void> _loadPhotos() async {
    try {
      final photos = await SchoolPhotos.of(_school);
      DateTime? admitted;
      if (widget.role == 'student') {
        final row = await supabase
            .from('school_memberships')
            .select('created_at')
            .eq('school_id', _school)
            .eq('user_id', _me)
            .maybeSingle();
        admitted = DateTime.tryParse(row?['created_at']?.toString() ?? '');
      }
      if (mounted) {
        setState(() {
          _photos = photos;
          _admitted = admitted;
        });
      }
    } catch (_) {
      // Sans réponse, on ne bloque personne.
      _admitted = null;
    }
  }

  /// Un élève admis sans photo. Il a sept jours, puis elle devient obligatoire.
  Widget? _photoGate() {
    final admitted = _admitted;
    if (admitted == null || _photos.containsKey(_me) || _photoLater) {
      return null;
    }
    return SchoolPhotoGate(
      school: widget.name,
      onAdd: () => _setPhoto(_me),
      onLater: DateTime.now().difference(admitted) < const Duration(days: 7)
          ? () => setState(() => _photoLater = true)
          : null,
    );
  }

  Future<void> _setPhoto(String student) async {
    if (await askSchoolPhoto(context, _school, student)) await _load();
  }

  Widget _photoRow(String student) => GlowRow(
    icon: Icons.badge_rounded,
    color: _photos.containsKey(student) ? Nuit.vert : Nuit.orange,
    title: 'Photo pour le bulletin',
    subtitle: _photos.containsKey(student)
        ? 'Toucher pour la changer'
        : 'Elle manque : toucher pour l’ajouter',
    onTap: () => _setPhoto(student),
  );

  /// Lit sans rien changer : l'espace n'a pas besoin d'être relu après.
  Future<void> _ask(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(e))));
      }
    }
  }

  Future<void> _run(Future<dynamic> Function() action) async {
    try {
      await action();
      CalendarService.changes.value++;
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(e))));
      }
    }
  }

  Future<void> _insert(
    String table,
    String title,
    List<SchoolField> fields, {
    SchoolRow extra = const {},
  }) async {
    final data = await schoolForm(context, title, fields);
    if (data == null) return;
    await _run(() async {
      final values = <String, dynamic>{'school_id': _school, ...extra};
      for (final entry in data.entries) {
        values[entry.key] = entry.value.isEmpty ? null : entry.value;
      }
      if (values['max_points'] != null) {
        values['max_points'] = num.parse(values['max_points'].toString());
      }
      await supabase.from(table).insert(values);
    });
  }

  Future<void> _item() async {
    final data = await schoolForm(context, 'Publier ou préparer un contenu', [
      const SchoolField(
        'kind',
        'Type',
        options: {
          'lesson': 'Leçon',
          'assignment': 'Devoir',
          'resource': 'Ressource',
          'announcement': 'Annonce',
          'timetable': 'Horaire',
        },
      ),
      const SchoolField('title', 'Titre'),
      const SchoolField('body', 'Contenu', optional: true),
      SchoolField(
        'class_id',
        'Classe',
        options: _classOptions,
        optional: _admin || _office,
      ),
      SchoolField(
        'subject_id',
        'Matière',
        options: options('school_subjects'),
        optional: _admin || _office,
      ),
      const SchoolField(
        'resource_url',
        'Lien HTTPS ou document',
        optional: true,
      ),
      const SchoolField(
        'starts_at',
        'Début du cours',
        optional: true,
        kind: FieldKind.moment,
      ),
      const SchoolField(
        'due_at',
        'À rendre pour',
        optional: true,
        kind: FieldKind.moment,
      ),
      const SchoolField(
        'max_points',
        'Barème du devoir (ex. 20)',
        optional: true,
        kind: FieldKind.number,
      ),
      const SchoolField(
        'max_attempts',
        'Nombre de remises (vide = sans limite)',
        optional: true,
        kind: FieldKind.number,
      ),
      const SchoolField(
        'published',
        'Publication',
        options: {'false': 'Brouillon', 'true': 'Publié'},
        initial: 'false',
      ),
    ]);
    if (data == null) return;
    await _run(() async {
      final values = <String, dynamic>{
        'school_id': _school,
        'created_by': supabase.auth.currentUser!.id,
      };
      for (final entry in data.entries) {
        if (entry.key == 'published') {
          values[entry.key] = entry.value == 'true';
        } else if (entry.key == 'max_points') {
          values[entry.key] = entry.value.isEmpty
              ? null
              : num.parse(entry.value);
        } else if (entry.key == 'max_attempts') {
          values[entry.key] = num.tryParse(entry.value)?.round();
        } else if (entry.value.isNotEmpty) {
          values[entry.key] = entry.value;
        }
      }
      await supabase.from('school_items').insert(values);
    });
  }

  Future<void> _review(SchoolRow request) async {
    final files = {
      for (final p in _people)
        if (p['role'] == 'student' && p['account'] == false)
          _id(p): [p['name'], if (p['number'] != null) p['number']].join(' · '),
    };
    final data = await schoolForm(
      context,
      'Demande de ${_name(request['user_id'])}',
      [
        const SchoolField(
          'decision',
          'Décision',
          options: {'accept': 'Accepter', 'refuse': 'Refuser'},
        ),
        SchoolField(
          'role',
          'Rôle si accepté',
          options: {
            'student': 'Élève',
            if (_admin)
              for (final r in staffRoles.reversed) r: memberRoles[r]!,
          },
          initial: 'student',
        ),
        if (files.isNotEmpty)
          SchoolField(
            'pupil',
            'Élève déjà inscrit par l’école ? Choisissez sa fiche',
            options: files,
            optional: true,
          ),
      ],
    );
    if (data == null) return;
    final file = data['pupil'] ?? '';
    try {
      await supabase.rpc(
        'colombe_review_request',
        params: {
          'p_request': _id(request),
          'p_accept': data['decision'] == 'accept',
          'p_role': data['role'],
          'p_pupil': file.isEmpty ? null : file,
        },
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(registryError(error))));
      }
    }
  }

  void _register() => _push(
    PeoplePage(
      registry: _registry,
      school: widget.name,
      onFollow: (student, klass) =>
          _openStudent({'user_id': student, 'class_id': klass}),
    ),
  );

  void _requestsList() => _openList(
    'Demandes',
    rows('school_membership_requests')
        .where((r) => r['status'] == 'pending')
        .toList(),
    Nuit.orange,
    tap: _review,
    label: (r) =>
        '${_name(r['user_id'])} · ${options('school_classes')[r['class_id']] ?? tr('Sans classe')}',
  );

  void _parentsList() => _openList(
    'Parents à valider',
    rows('school_parent_links').where((r) => r['status'] == 'pending').toList(),
    Nuit.rose,
    tap: _reviewChild,
    label: (r) =>
        '${_name(r['parent_id'])} · ${parentRelations[r['relation']]} de ${r['child_name']} ${r['child_class'] ?? ''}',
  );

  void _feesList() => _openList(
    'Frais scolaires',
    rows('school_fees').where((r) => r['cancelled_at'] == null).toList(),
    Nuit.vert,
    tap: _openFee,
    label: (r) =>
        '${r['title']} · ${money(num.parse(r['amount'].toString()), r['currency'])} · ${options('school_classes')[r['class_id']] ?? tr('Toute l’école')}',
  );

  /// L'espace du préfet, du secrétaire, du caissier ou du surveillant.
  Widget _officeSpace() {
    final role = widget.role, prefect = role == 'prefect';
    int waiting(String table) =>
        rows(table).where((r) => r['status'] == 'pending').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          memberRoles[role]!,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        GlowGrid(
          children: [
            GlowTile(
              icon: Icons.groups_rounded,
              color: Nuit.cyan,
              title: 'Élèves et personnel',
              subtitle: _registers ? 'Inscrire, classer, codes' : 'Le registre',
              onTap: _register,
            ),
            _newsTile(),
            if (_registers) ...[
              GlowTile(
                icon: Icons.pending_actions_rounded,
                color: Nuit.orange,
                title: 'Demandes',
                subtitle:
                    '${waiting('school_membership_requests')} ${tr('en attente')}',
                onTap: _requestsList,
              ),
              GlowTile(
                icon: Icons.family_restroom_rounded,
                color: Nuit.rose,
                title: 'Parents à valider',
                subtitle:
                    '${waiting('school_parent_links')} ${tr('en attente')}',
                onTap: _parentsList,
              ),
            ],
            _timetableTile('Emploi du temps'),
            if (role != 'cashier')
              GlowTile(
                icon: Icons.fact_check_rounded,
                color: Nuit.vert,
                title: 'Faire l’appel',
                subtitle: 'Toute la classe',
                onTap: _attendance,
              ),
            if (_registers)
              GlowTile(
                icon: Icons.campaign_rounded,
                color: Nuit.bleu,
                title: 'Programmer',
                subtitle: 'Cours, devoir ou annonce',
                onTap: _item,
              ),
            if (prefect) ...[
              GlowTile(
                icon: Icons.edit_note_rounded,
                color: Nuit.violet,
                title: 'Cotation',
                subtitle: 'Interrogations et examens',
                onTap: _gradebook,
              ),
              GlowTile(
                icon: Icons.leaderboard_rounded,
                color: Nuit.orange,
                title: 'Résultats',
                subtitle: 'Places et avis',
                onTap: _results,
              ),
              GlowTile(
                icon: Icons.description_rounded,
                color: Nuit.bleu,
                title: 'Bulletins',
                onTap: () =>
                    _show('Bulletins', _reports(rows('school_report_cards'))),
              ),
              _campusTile(),
              _quizTile(),
              _planTile(),
              _yearEndTile(),
              _statsTile(),
              if (_campusLife) _thesesTile(),
            ],
            if (_registers) _documentsTile(),
            if (role == 'cashier') ...[
              _financeTile(),
              GlowTile(
                icon: Icons.payments_rounded,
                color: Nuit.vert,
                title: 'Frais scolaires',
                subtitle: 'Noter un paiement',
                onTap: _feesList,
              ),
              GlowTile(
                icon: Icons.add_card_rounded,
                color: Nuit.bleu,
                title: 'Créer un frais',
                onTap: _createFee,
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  /// Corriger ou supprimer une ligne de l'organisation : année, classe, matière…
  Future<void> _change(
    String table,
    SchoolRow row,
    String title,
    List<SchoolField> fields, {
    Map<String, Object?>? key,
  }) async {
    final where = key ?? {'id': row['id']};
    final what = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (fields.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.edit_rounded, color: Nuit.aqua),
                title: const Text('Modifier'),
                onTap: () => Navigator.pop(context, 'edit'),
              ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline_rounded,
                color: Nuit.alerte,
              ),
              title: const Text('Supprimer'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (what == null || !mounted) return;
    if (what == 'delete') {
      if (!await _confirm(
        'Supprimer ?',
        'Possible seulement si rien ne s’en sert encore.',
        'Supprimer',
      )) {
        return;
      }
      await _run(
        () => supabase
            .from(table)
            .delete()
            .eq('school_id', _school)
            .match({for (final e in where.entries) e.key: e.value!})
            .select()
            .single(),
      );
      return;
    }
    final data = await schoolForm(context, title, fields);
    if (data == null) return;
    await _run(
      () => supabase
          .from(table)
          .update(data)
          .eq('school_id', _school)
          .match({for (final e in where.entries) e.key: e.value!})
          .select()
          .single(),
    );
  }

  String _name(Object? id) => _names[id.toString()] ?? id.toString();

  Future<void> _runParent(Future<dynamic> Function() action) async {
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(parentError(e))));
      }
    }
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  /// La direction choisit le vrai élève : le nom écrit par le parent ne suffit pas.
  Future<void> _reviewChild(SchoolRow link) async {
    final students = {
      for (final p in _people)
        if (p['role'] == 'student')
          _id(p): [
            p['name'],
            for (final c in p['classes'] as List)
              options('school_classes')[c] ?? '',
          ].join(' · '),
    };
    final data = await schoolForm(
      context,
      'Vérifiez l’identité du parent avant d’accepter',
      [
        const SchoolField(
          'decision',
          'Décision',
          options: {'accept': 'Accepter', 'refuse': 'Refuser'},
        ),
        SchoolField(
          'student',
          'Élève à relier : ${link['child_name']} ${link['child_class'] ?? ''}',
          options: students,
          optional: true,
        ),
      ],
    );
    if (data == null) return;
    await _runParent(
      () => supabase.rpc(
        'colombe_review_child',
        params: {
          'p_link': _id(link),
          'p_accept': data['decision'] == 'accept',
          'p_student': data['student']!.isEmpty ? null : data['student'],
        },
      ),
    );
  }

  Future<void> _removeChild(SchoolRow link) async {
    final own = link['parent_id'] == supabase.auth.currentUser?.id;
    final ok = await _confirm(
      'Retirer ce lien ?',
      own
          ? 'Vous ne verrez plus le suivi scolaire de cet enfant. Il faudra une nouvelle validation de l’école.'
          : '${_name(link['parent_id'])} ne verra plus le suivi de ${_name(link['student_id'])}.',
      'Retirer',
    );
    if (!ok) return;
    if (own && _parentOnly && _myChildren.length == 1) {
      try {
        await supabase.rpc(
          'colombe_remove_child_link',
          params: {'p_link': _id(link)},
        );
        if (mounted) Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(parentError(e))));
        }
      }
      return;
    }
    await _runParent(
      () => supabase.rpc(
        'colombe_remove_child_link',
        params: {'p_link': _id(link)},
      ),
    );
  }

  Future<void> _contact(String child) => _push(
    SchoolContactsPage(
      work: _work,
      student: child,
      roles: memberRoles,
      onWrite: _write,
    ),
  );

  Future<void> _write(String user, String name) async {
    try {
      final conversation = await supabase.rpc(
        'create_direct_conversation',
        params: {'other_user_id': user},
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatPage(
            conversationId: conversation.toString(),
            title: name,
            counterpartId: user,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Discussion impossible pour le moment.'),
          ),
        );
      }
    }
  }

  Future<void> _justify(SchoolRow absence) async {
    final data = await schoolForm(
      context,
      'Justifier auprès de l’école',
      const [SchoolField('text', 'Raison de l’absence ou du retard')],
    );
    if (data == null) return;
    await _runParent(
      () => supabase.rpc(
        'colombe_justify_absence',
        params: {
          'p_school': _school,
          'p_class': absence['class_id'],
          'p_student': absence['student_id'],
          'p_day': absence['day'],
          'p_text': data['text'],
        },
      ),
    );
  }

  Future<void> _sign(SchoolRow report) async {
    if (!await _confirm(
      'Signer ce bulletin ?',
      'L’école verra que vous l’avez lu, avec la date et votre nom.',
      'Signer',
    )) {
      return;
    }
    await _runParent(
      () => supabase.rpc(
        'colombe_sign_report',
        params: {'p_report': _id(report)},
      ),
    );
  }

  Future<void> _createFee() async {
    final data = await schoolForm(context, 'Demander un frais', [
      const SchoolField('title', 'Nom (ex. Minerval 2e trimestre)'),
      const SchoolField('amount', 'Montant par élève', kind: FieldKind.number),
      const SchoolField(
        'currency',
        'Devise',
        options: currencies,
        initial: 'USD',
      ),
      SchoolField(
        'class',
        'Classe (vide = toute l’école)',
        options: _classOptions,
        optional: true,
      ),
      const SchoolField('due', 'À payer avant le', kind: FieldKind.day),
    ]);
    if (data == null) return;
    try {
      await supabase.rpc(
        'colombe_create_fee',
        params: {
          'p_school': _school,
          'p_class': data['class']!.isEmpty ? null : data['class'],
          'p_title': data['title'],
          'p_amount': num.parse(data['amount']!),
          'p_currency': data['currency'],
          'p_due': data['due'],
        },
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(feeError(e))));
      }
    }
  }

  Future<void> _openFee(SchoolRow fee) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FeePage(fee: fee, finance: _finance),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _attachFile(SchoolRow item) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: [
        'pdf',
        'jpg',
        'jpeg',
        'png',
        'webp',
        'mp4',
        'docx',
        'pptx',
      ],
    );
    if (files.isEmpty || !mounted) return;
    final file = files.single;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    await _run(() async {
      if (bytes.lengthInBytes > 26214400) {
        throw Exception('Taille maximale de 25 Mo.');
      }
      final types = {
        'pdf': 'application/pdf',
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'png': 'image/png',
        'webp': 'image/webp',
        'mp4': 'video/mp4',
        'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      };
      final mime = types[file.extension?.toLowerCase()];
      if (mime == null) throw Exception('Format non pris en charge.');
      final safeName = file.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final path =
          '$_school/${_id(item)}/${supabase.auth.currentUser!.id}/${DateTime.now().microsecondsSinceEpoch}_$safeName';
      final bucket = supabase.storage.from('school-files');
      await bucket.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: mime),
      );
      try {
        await supabase
            .from('school_items')
            .update({'object_path': path})
            .eq('id', _id(item))
            .select()
            .single();
      } catch (_) {
        await bucket.remove([path]);
        rethrow;
      }
    });
  }

  Future<void> _downloadFile(String path) async {
    await _run(() async {
      final bytes = await supabase.storage.from('school-files').download(path);
      await FilePicker.saveFile(fileName: path.split('/').last, bytes: bytes);
    });
  }

  Future<void> _openItem(SchoolRow item) async {
    if (!mounted) return;
    final editor = _admin || _teacher || _registers;
    if (item['quiz'] == true) {
      if (!editor) unawaited(SchoolWork.read(_id(item)));
      return _push(
        QuizPage(
          item: _id(item),
          students: _parentOnly ? _childrenIn(item['class_id']) : const [],
          onEdit: _newQuiz,
        ),
      );
    }
    final late =
        DateTime.tryParse('${item['due_at']}')?.isBefore(DateTime.now()) ??
        false;
    final copy = rows('school_submissions')
        .where((r) => r['item_id'] == _id(item) && r['student_id'] == _me)
        .firstOrNull;
    if (!editor) unawaited(SchoolWork.read(_id(item)));
    final readers = editor && item['published'] == true
        ? SchoolWork.readers(_id(item))
        : null;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_label(item)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (item['body'] ?? '').toString() +
                    (item['resource_url'] == null
                        ? ''
                        : '\n${item['resource_url']}') +
                    (item['max_attempts'] == null
                        ? ''
                        : '\n\n${tr('Remises possibles')} : ${item['max_attempts']}'),
              ),
              if (readers != null)
                FutureBuilder(
                  future: readers,
                  builder: (_, seen) => seen.data == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            'Vu par ${seen.data!.read} personne(s) sur ${seen.data!.total}',
                            style: const TextStyle(color: Nuit.soft),
                          ),
                        ),
                ),
              if (widget.role == 'student' &&
                  item['kind'] == 'assignment' &&
                  late &&
                  copy == null)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'La date est passée : écris à ton professeur.',
                    style: TextStyle(color: Nuit.attention),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
          if (item['object_path'] != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'download'),
              child: const Text('Télécharger le fichier'),
            ),
          if (editor)
            TextButton(
              onPressed: () => Navigator.pop(context, 'attach'),
              child: const Text('Joindre un fichier'),
            ),
          if (editor)
            TextButton(
              onPressed: () => Navigator.pop(context, 'edit'),
              child: const Text('Modifier'),
            ),
          if (widget.role == 'student' &&
              item['kind'] == 'assignment' &&
              !late &&
              copy?['score'] == null)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'submit'),
              child: Text(copy == null ? 'Répondre' : 'Refaire ma copie'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'attach') return _attachFile(item);
    if (action == 'download') {
      return _downloadFile(item['object_path'] as String);
    }
    if (action == 'edit') {
      final data = await schoolForm(context, 'Modifier le contenu', [
        SchoolField('title', 'Titre', initial: _label(item)),
        SchoolField(
          'body',
          'Contenu',
          optional: true,
          initial: (item['body'] ?? '').toString(),
        ),
        SchoolField(
          'resource_url',
          'Lien HTTPS',
          optional: true,
          initial: (item['resource_url'] ?? '').toString(),
        ),
        SchoolField(
          'published',
          'Publication',
          options: const {'false': 'Brouillon', 'true': 'Publié'},
          initial: item['published'].toString(),
        ),
      ]);
      if (data != null) {
        await _run(
          () => supabase
              .from('school_items')
              .update({
                'title': data['title'],
                'body': data['body'],
                'resource_url': data['resource_url']!.isEmpty
                    ? null
                    : data['resource_url'],
                'published': data['published'] == 'true',
                'updated_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('id', _id(item))
              .select()
              .single(),
        );
      }
      return;
    }
    if (action != 'submit' || !mounted) return;
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SubmitPage(
          item: item,
          before: copy,
          send: (answer, kept, added) => _work.submit(
            _id(item),
            submission: copy == null ? null : _id(copy),
            answer: answer,
            kept: kept,
            added: added,
          ),
        ),
      ),
    );
    if (done != true || !mounted) return;
    // Le rappel de ce devoir n'est plus utile.
    NoticeService.soon();
    CalendarService.changes.value++;
    await _load(silent: true);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Copie rendue.')));
    }
  }

  Future<void> _grade(SchoolRow submission) => _push(
    CopyPage(
      item: rows('school_items')
          .where((i) => i['id'] == submission['item_id'])
          .firstOrNull,
      copy: submission,
      name: _name(submission['student_id']),
      grade: (score, feedback) => supabase.rpc(
        'colombe_grade',
        params: {
          'p_submission': _id(submission),
          'p_score': score,
          'p_feedback': feedback,
        },
      ),
    ),
  );

  Future<void> _payment() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanPaymentPage(school: _school, name: widget.name),
      ),
    );
    await _load(silent: true);
  }

  Future<void> _push(Widget page) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (mounted) await _load(silent: true);
  }

  Future<void> _attendance() => _push(RollPage(grades: _grades));
  Future<void> _gradebook() => _push(GradebookPage(grades: _grades));
  Future<void> _results() =>
      _push(ResultsPage(grades: _grades, onPrint: _printClass));

  void _openMarks(String student, String title) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          MarksPage(grades: _grades, student: student, title: title),
    ),
  );

  String _day(Object? value) {
    final day = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return day == null ? '' : '${day.day}/${day.month}/${day.year}';
  }

  /// Ce qui s'imprime sur un bulletin, avec ses matières.
  Future<ReportSheet> _sheet(
    SchoolRow report,
    List<SchoolRow> lines,
    SchoolRow school,
    Uint8List? logo,
    Uint8List? stamp,
    String? seal,
  ) async {
    final path =
        report['photo_path']?.toString() ??
        _photos[report['student_id'].toString()];
    Uint8List? photo;
    try {
      if (path != null) photo = await SchoolPhotos.load(path);
    } catch (_) {
      // Le bulletin sort quand même, avec un cadre vide.
    }
    String part(Object? score, Object? max) =>
        max == null ? '-' : '${points(score)} / ${points(max)}';
    String rate(Object? value) => value == null ? '-' : points(value);
    return ReportSheet(
      school: (school['name'] ?? widget.name).toString(),
      address: [
        for (final key in ['address', 'phone', 'approval'])
          if ((school[key] ?? '').toString().isNotEmpty) school[key],
      ].join(' - '),
      motto: (school['motto'] ?? '').toString(),
      logo: logo,
      stamp: stamp,
      student: _name(report['student_id']),
      seal: seal,
      national:
          (_people
                      .where((p) => p['id'] == report['student_id'])
                      .firstOrNull?['national'] ??
                  '')
              .toString(),
      klass: options('school_classes')[report['class_id'].toString()] ?? '',
      term: options('school_terms')[report['term_id'].toString()] ?? '',
      summary: (report['summary'] ?? '').toString(),
      validated: _day(report['validated_at']),
      signed: report['signed_at'] == null
          ? null
          : '${_name(report['signed_by'])}, le ${_day(report['signed_at'])}',
      photo: photo,
      conduct: conducts[report['conduct']] ?? '',
      remark: (report['remark'] ?? '').toString(),
      lines: [
        for (final l in lines)
          (
            subject: l['subject'].toString(),
            work: part(l['work_score'], l['work_max']),
            exam: part(l['exam_score'], l['exam_max']),
            total: part(l['total'], l['total_max']),
            percent: rate(l['percent']),
            average: rate(l['class_percent']),
            remark: (l['remark'] ?? '').toString(),
          ),
      ],
      totals: report['percent'] == null
          ? null
          : (
              subject: 'Total',
              work: '',
              exam: '',
              total: part(report['total'], report['total_max']),
              percent: rate(report['percent']),
              average: '',
              remark: (report['mention'] ?? '').toString(),
            ),
    );
  }

  Future<void> _print(List<SchoolRow> reports, String fileName) async {
    try {
      final lines = await _grades.reportLines([
        for (final r in reports) _id(r),
      ]);
      final school = await _registry.identity();
      final logo = await Registry.image(school['logo_path']);
      final stamp = _admin ? await Registry.image(school['stamp_path']) : null;
      var seals = const <String, String>{};
      try {
        seals = await Workshop.seals('report', [
          for (final r in reports) _id(r),
        ]);
      } catch (_) {
        // Le bulletin sort quand même, sans code de contrôle.
      }
      final sheets = [
        for (final r in reports)
          await _sheet(
            r,
            lines[_id(r)] ?? const [],
            school,
            logo,
            stamp,
            seals[_id(r)],
          ),
      ];
      final bytes = await compute(reportsPdf, sheets);
      await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/pdf',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Export PDF impossible.')));
      }
    }
  }

  Future<void> _exportReport(SchoolRow report) =>
      _print([report], 'bulletin-COLOMBE.pdf');

  Future<void> _printClass(String klass, String term) async {
    final reports = List<SchoolRow>.from(
      await supabase
          .from('school_report_cards')
          .select()
          .eq('class_id', klass)
          .eq('term_id', term)
          .eq('published', true)
          .order('rank'),
    );
    await _print(reports, 'bulletins-de-la-classe-COLOMBE.pdf');
  }

  void _openCampus() => _push(
    CampusPage(campus: Campus(_school), role: widget.role, onItem: _openItem),
  );

  Widget _campusTile() => GlowTile(
    icon: Icons.account_balance_rounded,
    color: Nuit.violet,
    title: 'Cours et modules',
    subtitle: 'Leçons, progression, canal',
    onTap: _openCampus,
  );

  void _openClassChat(SchoolRow row) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SchoolChatPage(
          school: _school,
          classId: _id(row),
          title: _label(row),
        ),
      ),
    );
  }

  Widget _section(
    String title,
    List<SchoolRow> data, {
    VoidCallback? add,
    void Function(SchoolRow)? tap,
    String Function(SchoolRow)? label,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: ExpansionTile(
      leading: GlowIcon(_sectionIcon(title), color: Nuit.of(title), size: 40),
      title: Text(
        '$title (${data.length})',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      trailing: add == null
          ? null
          : IconButton(
              tooltip: tr('Ajouter'),
              onPressed: add,
              icon: const Icon(Icons.add),
            ),
      children: [
        if (data.isEmpty) const ListTile(title: Text('Aucun élément')),
        for (final row in data.take(60))
          ListTile(
            title: Text(label?.call(row) ?? _label(row)),
            onTap: tap == null ? null : () => tap(row),
          ),
        if (data.length > 60)
          ListTile(
            title: Text('Voir les ${data.length}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () =>
                _openList(title, data, Nuit.of(title), tap: tap, label: label),
          ),
      ],
    ),
  );

  void _openList(
    String title,
    List<SchoolRow> data,
    Color color, {
    void Function(SchoolRow)? tap,
    String Function(SchoolRow)? label,
  }) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _LongList(
        title: title,
        icon: _sectionIcon(title),
        color: color,
        rows: data,
        label: label ?? _label,
        tap: tap,
      ),
    ),
  );

  void _show(String title, Widget child) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => SpacePage(title: title, child: child),
    ),
  );

  List<SchoolRow> _own(String table) =>
      rows(table)
          .where((r) => r['student_id'] == supabase.auth.currentUser?.id)
          .toList();

  List<SchoolRow> get _published =>
      rows('school_items').where((r) => r['published'] == true).toList();

  Widget _dashboard() => StudentDashboard(
    items: _published,
    submissions: _own('school_submissions'),
    attendance: _own('school_attendance'),
    subjects: rows('school_subjects'),
    marks: _marks,
    now: DateTime.now(),
    onOpen: (view) => switch (view) {
      SchoolView.homework => _show('Mes devoirs', _homework()),
      SchoolView.courses => _show('Cours en ligne', _courses()),
      SchoolView.report => _show(
        'Bulletin',
        _reports(_own('school_report_cards')),
      ),
      SchoolView.attendance => _show(
        'Présences',
        AttendanceView(
          attendance: _own('school_attendance'),
          now: DateTime.now(),
        ),
      ),
      SchoolView.dashboard => null,
    },
    onOpenItem: _openItem,
  );

  Widget _homework() => HomeworkView(
    items: _published,
    submissions: _teacher || _admin
        ? rows('school_submissions')
        : _own('school_submissions'),
    subjects: rows('school_subjects'),
    now: DateTime.now(),
    staff: _teacher || _admin,
    onOpen: _openItem,
  );

  Widget _courses() => CoursesView(
    items: _published,
    subjects: rows('school_subjects'),
    now: DateTime.now(),
    onOpen: _openItem,
  );

  Widget _reports(List<SchoolRow> reports) => ReportsView(
    school: widget.name,
    reports: reports,
    terms: rows('school_terms'),
    classes: rows('school_classes'),
    nameFor: (id) => _names[id] ?? 'Élève',
    onDownload: _exportReport,
    linesFor: (id) async =>
        (await _grades.reportLines([id]))[id] ?? const <SchoolRow>[],
    photoFor: (report) =>
        report['photo_path']?.toString() ??
        _photos[report['student_id'].toString()],
  );

  List<SchoolRow> _of(String table, String student) =>
      rows(table).where((r) => r['student_id'] == student).toList();

  Future<void> _openStudent(SchoolRow enrollment) async {
    final id = enrollment['user_id'].toString();
    var attendance = const <SchoolRow>[], submissions = const <SchoolRow>[];
    await _ask(() async {
      Future<List<SchoolRow>> mine(String table) async => List<SchoolRow>.from(
        await supabase
            .from(table)
            .select()
            .eq('school_id', _school)
            .eq('student_id', id)
            .limit(1000),
      );
      (attendance, submissions) = await (
        mine('school_attendance'),
        mine('school_submissions'),
      ).wait;
    });
    if (!mounted) return;
    _show(
      'Fiche élève · ${_name(id)}',
      Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: IdPhoto(_photos[id], width: 96),
            ),
          ),
          if (_admin) _photoRow(id),
          StudentSheet(
            items: _published
                .where((i) => i['class_id'] == enrollment['class_id'])
                .toList(),
            submissions: submissions,
            attendance: attendance,
            now: DateTime.now(),
            onAttendance: () => _show(
              'Présences · ${_name(id)}',
              AttendanceView(attendance: attendance, now: DateTime.now()),
            ),
          ),
          GlowRow(
            icon: Icons.bar_chart_rounded,
            color: Nuit.bleu,
            title: 'Notes',
            subtitle: 'Par période et par matière',
            onTap: () => _openMarks(id, 'Notes · ${_name(id)}'),
          ),
          StudentLife(
            school: _school,
            student: id,
            name: _name(id),
            staff: true,
          ),
        ],
      ),
    );
  }

  void _followStudents() => _openList(
    'Suivi par élève',
    _ofYear('school_enrollments'),
    Nuit.orange,
    tap: _openStudent,
    label: (r) =>
        '${_name(r['user_id'])} · ${options('school_classes')[r['class_id']] ?? ''}',
  );

  void _teachers() => _openList(
    'Suivi par professeur',
    rows('school_memberships').where((r) => r['role'] == 'teacher').toList(),
    Nuit.violet,
    label: (r) => _name(r['user_id']),
    tap: (r) => _show(
      'Fiche professeur · ${_name(r['user_id'])}',
      TeacherSheet(
        teacher: r['user_id'].toString(),
        items: rows('school_items'),
        submissions: rows('school_submissions'),
        now: DateTime.now(),
      ),
    ),
  );

  void _toGrade() => _openList(
    'Copies à corriger',
    rows('school_submissions').where((r) => r['graded_at'] == null).toList(),
    Nuit.violet,
    tap: _grade,
    label: (r) =>
        '${_name(r['student_id'])} · ${options('school_items')[r['item_id']] ?? 'Devoir'}',
  );

  Future<void> _hours() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => SchoolHoursPage(
        school: _school,
        classes: {for (final r in _classes) '${r['id']}': '${r['name']}'},
      ),
    ),
  );

  /// Espace enseignant ou administrateur, en tuiles.
  Widget _staffSpace() {
    final waiting = rows('school_submissions')
        .where((r) => r['graded_at'] == null)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _admin ? '🏛️ Espace administrateur' : '👩‍🏫 Espace enseignant',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        GlowGrid(
          children: [
            if (_admin) ...[
              GlowTile(
                icon: Icons.group_add_rounded,
                color: Nuit.cyan,
                title: 'Élèves et personnel',
                subtitle: 'Inscrire, rôles, codes',
                onTap: _register,
              ),
              GlowTile(
                icon: Icons.domain_rounded,
                color: Nuit.violet,
                title: 'Identité de l’école',
                subtitle: 'Nom, logo, cachet',
                onTap: () => _push(SchoolIdentityPage(registry: _registry)),
              ),
              GlowTile(
                icon: Icons.child_care_rounded,
                color: Nuit.orange,
                title: 'Suivi par élève',
                subtitle: 'Présences, devoirs, notes',
                onTap: _followStudents,
              ),
              GlowTile(
                icon: Icons.co_present_rounded,
                color: Nuit.violet,
                title: 'Suivi par professeur',
                subtitle: 'Cours donnés, corrections',
                onTap: _teachers,
              ),
              GlowTile(
                icon: Icons.schedule_rounded,
                color: Nuit.bleu,
                title: 'Horaires',
                subtitle: 'Début, récréation, fin',
                onTap: _hours,
              ),
              _financeTile(),
              GlowTile(
                icon: Icons.payments_rounded,
                color: Nuit.vert,
                title: 'Créer un frais',
                onTap: _createFee,
              ),
              _documentsTile(),
              _statsTile(),
              GlowTile(
                icon: Icons.credit_card_rounded,
                color: Nuit.bleu,
                title: 'Paiements',
                subtitle: 'M-Pesa, Airtel, Orange, Visa',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PaymentPage()),
                ),
              ),
            ] else ...[
              GlowTile(
                icon: Icons.event_available_rounded,
                color: Nuit.cyan,
                title: 'Programmer',
                subtitle: 'Cours, devoir ou annonce',
                onTap: _item,
              ),
              GlowTile(
                icon: Icons.child_care_rounded,
                color: Nuit.orange,
                title: 'Mes élèves',
                onTap: _followStudents,
              ),
            ],
            GlowTile(
              icon: Icons.assignment_rounded,
              color: Nuit.rose,
              title: 'Devoirs',
              onTap: () => _show('Devoirs', _homework()),
            ),
            GlowTile(
              icon: Icons.rate_review_rounded,
              color: Nuit.violet,
              title: 'Copies à corriger',
              subtitle: '$waiting en attente',
              onTap: _toGrade,
            ),
            GlowTile(
              icon: Icons.fact_check_rounded,
              color: Nuit.vert,
              title: 'Faire l’appel',
              subtitle: 'Toute la classe',
              onTap: _attendance,
            ),
            GlowTile(
              icon: Icons.edit_note_rounded,
              color: Nuit.violet,
              title: 'Cotation',
              subtitle: 'Interrogations et examens',
              onTap: _gradebook,
            ),
            GlowTile(
              icon: Icons.leaderboard_rounded,
              color: Nuit.orange,
              title: 'Résultats',
              subtitle: 'Places, avis, publication',
              onTap: _results,
            ),
            _campusTile(),
            _newsTile(),
            _timetableTile('Emploi du temps'),
            _quizTile(),
            _planTile(),
            if (_admin) _yearEndTile(),
            if (_campusLife) _thesesTile(),
            GlowTile(
              icon: Icons.podcasts_rounded,
              color: Nuit.cyan,
              title: 'Cours programmés',
              onTap: () => _show('Cours en ligne', _courses()),
            ),
            GlowTile(
              icon: Icons.description_rounded,
              color: Nuit.bleu,
              title: 'Bulletins',
              onTap: () =>
                  _show('Bulletins', _reports(rows('school_report_cards'))),
            ),
            GlowTile(
              icon: Icons.forum_rounded,
              color: Nuit.cyan,
              title: 'Groupes de classe',
              onTap: () => _openList(
                'Ma classe',
                _classes,
                Nuit.cyan,
                tap: _openClassChat,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  static IconData _sectionIcon(String title) => switch (title) {
    'Groupes' => Icons.groups_rounded,
    'Notifications' => Icons.notifications_rounded,
    'Suivi par élève' => Icons.child_care_rounded,
    'Suivi par professeur' => Icons.co_present_rounded,
    'Copies à corriger' => Icons.rate_review_rounded,
    'Discussion de classe' || 'Ma classe' => Icons.chat_bubble_rounded,
    'Cours, devoirs et annonces' || 'Devoirs' => Icons.assignment_rounded,
    'Remises' => Icons.upload_file_rounded,
    'Bulletins' || 'Bulletin' => Icons.description_rounded,
    'Présences' => Icons.fact_check_rounded,
    'Frais scolaires' || 'Paiements' => Icons.payments_rounded,
    'Demandes' || 'Parents à valider' => Icons.pending_actions_rounded,
    'Années' || 'Périodes' => Icons.calendar_month_rounded,
    'Classes' || 'Inscriptions en classe' => Icons.class_rounded,
    'Matières' || 'Mes cours' => Icons.menu_book_rounded,
    _ => Icons.groups_rounded,
  };

  Widget _studentOverview() {
    final published = rows('school_items').where((r) => r['published'] == true);
    final uid = supabase.auth.currentUser?.id;
    final submitted = rows('school_submissions')
        .where((r) => r['student_id'] == uid)
        .map((r) => r['item_id'])
        .toSet();
    final assignments = published
        .where((r) => r['kind'] == 'assignment' && !submitted.contains(r['id']))
        .toList();
    final now = DateTime.now();
    final upcoming =
        published.where((r) {
          final start = DateTime.tryParse(r['starts_at']?.toString() ?? '');
          return r['kind'] == 'timetable' &&
              start != null &&
              !start.isBefore(now);
        }).toList()..sort(
          (a, b) =>
              DateTime.parse(a['starts_at'])
                  .compareTo(DateTime.parse(b['starts_at'])),
        );
    Widget card(
      IconData icon,
      Color color,
      String title,
      String subtitle,
      VoidCallback? onTap,
    ) => GlowRow(
      icon: icon,
      color: color,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
    final next = upcoming.firstOrNull;
    final start = next == null
        ? null
        : DateTime.tryParse(next['starts_at'].toString())?.toLocal();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.name,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        const Text(
          '🎒 Espace élève',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        GlowGrid(
          children: [
            GlowTile(
              icon: Icons.assignment_rounded,
              color: Nuit.orange,
              title: 'Devoirs',
              subtitle: '${assignments.length} à rendre',
              onTap: () => _show('Mes devoirs', _homework()),
            ),
            _campusTile(),
            _newsTile(),
            _timetableTile('Mon emploi du temps'),
            if (_campusLife) ...[
              GlowTile(
                icon: Icons.workspace_premium_rounded,
                color: Nuit.vert,
                title: 'Mon parcours',
                subtitle: 'Cours à choisir, crédits',
                onTap: () => _push(
                  PathPage(
                    university: _university,
                    registry: _registry,
                    student: _me,
                  ),
                ),
              ),
              _thesesTile(),
            ],
            GlowTile(
              icon: Icons.fact_check_rounded,
              color: Nuit.vert,
              title: 'Présences',
              onTap: () => _show(
                'Présences',
                AttendanceView(
                  attendance: _own('school_attendance'),
                  now: DateTime.now(),
                ),
              ),
            ),
            GlowTile(
              icon: Icons.description_rounded,
              color: Nuit.bleu,
              title: 'Bulletin',
              onTap: () =>
                  _show('Bulletin', _reports(_own('school_report_cards'))),
            ),
            GlowTile(
              icon: Icons.bar_chart_rounded,
              color: Nuit.violet,
              title: 'Mes notes',
              subtitle: switch (averageOfMarks(_marks)) {
                null => 'Pas encore de note',
                final a => 'Moyenne ${markLabel(a)}/20',
              },
              onTap: () => _openMarks(_me, 'Mes notes'),
            ),
            GlowTile(
              icon: Icons.forum_rounded,
              color: Nuit.cyan,
              title: 'Ma classe',
              onTap: () => _openList(
                'Ma classe',
                _classes,
                Nuit.cyan,
                tap: _openClassChat,
              ),
            ),
            GlowTile(
              icon: Icons.smart_toy_rounded,
              color: Nuit.violet,
              title: 'Assistant IA',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AiAssistantPage()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _decisionOf(_me),
        StudentLife(
          school: _school,
          student: supabase.auth.currentUser?.id ?? '',
          name: 'Félicitations',
        ),
        GlowRow(
          icon: Icons.stairs_rounded,
          color: Nuit.violet,
          title: 'Espaces par niveau',
          subtitle: 'De la maternelle à l’université',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SchoolLevelsPage()),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Aujourd’hui',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        card(
          Icons.assignment_outlined,
          Nuit.orange,
          'À rendre',
          '${assignments.length} devoir(s)',
          assignments.isEmpty ? null : () => _openItem(assignments.first),
        ),
        card(
          Icons.check_circle_outline,
          Nuit.vert,
          'Devoirs rendus',
          '${submitted.length} remise(s)',
          null,
        ),
        card(
          Icons.event_outlined,
          Nuit.rose,
          'Prochain cours',
          next == null
              ? 'Aucun cours prévu'
              : '${_label(next)} · ${start!.day}/${start.month} ${start.hour} h ${start.minute.toString().padLeft(2, '0')}',
          next == null ? null : () => _openItem(next),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => widget.view == null
      ? _console()
      : Scaffold(
          appBar: AppBar(
            title: GlowTitle(switch (widget.view!) {
              SchoolView.courses => 'Cours en ligne',
              SchoolView.homework => 'Mes devoirs',
              SchoolView.dashboard => 'Mon tableau de bord',
              SchoolView.report => 'Bulletin',
              SchoolView.attendance => 'Présences',
            }),
            actions: [
              IconButton(
                tooltip: tr('Actualiser'),
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? OfflineSchools(onRetry: _load, school: _school)
              : _photoGate() ??
                    SpaceBody(
                      child: switch (widget.view!) {
                        SchoolView.courses => _courses(),
                        SchoolView.homework => _homework(),
                        SchoolView.dashboard =>
                          _teacher ? _staffSpace() : _dashboard(),
                        SchoolView.report => _reports(
                          _teacher
                              ? rows('school_report_cards')
                              : _own('school_report_cards'),
                        ),
                        SchoolView.attendance => AttendanceView(
                          attendance: _own('school_attendance'),
                          now: DateTime.now(),
                        ),
                      },
                    ),
        );

  Widget _console() => Scaffold(
    appBar: AppBar(
      title: Text(widget.name),
      actions: [
        if (widget.onSchools != null)
          IconButton(
            tooltip: tr('Autres écoles'),
            onPressed: widget.onSchools,
            icon: const Icon(Icons.swap_horiz_rounded),
          ),
        const NoticeBell(),
        IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? OfflineSchools(onRetry: _load, school: _school)
        : _photoGate() ??
              ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  SchoolToday(_school),
                  if (_admin || _teacher || _office) _yearChoice(),
                  if (widget.role == 'student') _studentOverview(),
                  if (_admin || _teacher) _staffSpace(),
                  if (_office) _officeSpace(),
                  if (_parentOnly || _myChildren.isNotEmpty)
                    ParentOverview(
                      links: _myChildren,
                      classes: _classes,
                      enrollments: _ofYear('school_enrollments'),
                      items: rows('school_items'),
                      submissions: rows('school_submissions'),
                      attendance: rows('school_attendance'),
                      reports: rows('school_report_cards'),
                      terms: rows('school_terms'),
                      fees: rows('school_fees'),
                      feePayments: rows('school_fee_payments'),
                      feesFor: _feesFor,
                      nameFor: (id) => _names[id] ?? id,
                      onOpenItem: _openItem,
                      onJustify: _justify,
                      onSign: _sign,
                      onDownload: _exportReport,
                      onContact: _contact,
                      onRemove: _removeChild,
                      life: (child, name) => Column(
                        children: [
                          _photoRow(child),
                          _decisionOf(child),
                          if (_campusLife)
                            GlowRow(
                              icon: Icons.workspace_premium_rounded,
                              color: Nuit.vert,
                              title: 'Crédits et relevé',
                              onTap: () => _show(
                                'Crédits · $name',
                                CreditsView(
                                  university: _university,
                                  registry: _registry,
                                  student: child,
                                ),
                              ),
                            ),
                          GlowRow(
                            icon: Icons.calendar_view_week_rounded,
                            color: Nuit.rouge,
                            title: 'Emploi du temps',
                            subtitle: 'Chaque jour de la semaine',
                            onTap: _timetable,
                          ),
                          GlowRow(
                            icon: Icons.campaign_rounded,
                            color: Nuit.rose,
                            title: 'Fil de l’école',
                            subtitle: 'Annonces, documents, agenda',
                            onTap: () => _news({
                              for (final e in rows('school_enrollments'))
                                if (e['user_id'] == child) '${e['class_id']}',
                            }),
                          ),
                          GlowRow(
                            icon: Icons.forum_rounded,
                            color: Nuit.vert,
                            title: 'Écrire à l’école',
                            subtitle: 'Ses professeurs et la direction',
                            onTap: () => _contact(child),
                          ),
                          GlowRow(
                            icon: Icons.account_balance_rounded,
                            color: Nuit.violet,
                            title: 'Cours et modules',
                            subtitle: 'Ce que la classe apprend',
                            onTap: _openCampus,
                          ),
                          GlowRow(
                            icon: Icons.bar_chart_rounded,
                            color: Nuit.bleu,
                            title: 'Notes',
                            subtitle: 'Par période et par matière',
                            onTap: () => _openMarks(child, 'Notes · $name'),
                          ),
                          GlowRow(
                            icon: Icons.description_rounded,
                            color: Nuit.violet,
                            title: 'Bulletin complet',
                            subtitle: 'Matières, place et appréciations',
                            onTap: () => _show(
                              'Bulletin · $name',
                              _reports(_of('school_report_cards', child)),
                            ),
                          ),
                          StudentLife(
                            school: _school,
                            student: child,
                            name: name,
                            parent: true,
                          ),
                        ],
                      ),
                    ),
                  if (_admin)
                    SchoolOverview(
                      name: widget.name,
                      classes: rows('school_classes'),
                      members: rows('school_memberships'),
                      attendance: rows('school_attendance'),
                      pending: rows('school_membership_requests')
                          .where((r) => r['status'] == 'pending')
                          .toList(),
                      days: _overviewDays,
                      onDaysChanged: (days) {
                        setState(() {
                          _overviewDays = days;
                          _presence = null;
                        });
                        unawaited(_measure());
                      },
                      measured: _presence,
                      onReview: _review,
                      nameFor: (id) => _names[id] ?? id,
                    ),
                  if (_admin || _teacher) ...[
                    const Padding(
                      padding: EdgeInsets.only(top: 6, bottom: 6),
                      child: Text(
                        'Gestion',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    _section(
                      'Cours, devoirs et annonces',
                      _ofYear('school_items'),
                      add: _admin || _teacher ? _item : null,
                      tap: _openItem,
                      label: (r) =>
                          '${_label(r)} · ${r['published'] == true ? 'Publié' : 'Brouillon'}',
                    ),
                    if (!_parentOnly) ...[
                      _section(
                        'Remises',
                        rows('school_submissions'),
                        tap: _admin || _teacher ? _grade : null,
                        label: (r) =>
                            '${_name(r['student_id'])} · ${options('school_items')[r['item_id']] ?? ''}${r['score'] == null ? '' : ' · ${points(r['score'])}'}',
                      ),
                      _section(
                        'Bulletins',
                        rows('school_report_cards'),
                        add: _admin ? _results : null,
                        tap: _exportReport,
                        label: (r) =>
                            '${widget.role == 'student' ? '' : '${_name(r['student_id'])} · '}${r['summary'] ?? ''}${r['signed_at'] == null ? '' : ' · Signé par le parent'}',
                      ),
                      _section(
                        'Présences',
                        rows('school_attendance'),
                        add: _admin || _teacher ? _attendance : null,
                        label: (r) =>
                            '${widget.role == 'student' ? '' : '${_name(r['student_id'])} · '}${r['day']} · ${const {'present': 'Présent', 'absent': 'Absent', 'late': 'Retard'}[r['status']] ?? r['status']}${(r['justification'] ?? '').toString().isEmpty ? '' : ' · ${r['justified_by'] == null ? 'Note' : 'Justifié par le parent'} : ${r['justification']}'}',
                      ),
                    ],
                  ],
                  if (widget.role == 'student')
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        'Rôle · Élève',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  if (widget.role == 'student' &&
                      rows('school_fees').isNotEmpty)
                    ExpansionTile(
                      title: const Text('Frais scolaires'),
                      children: [FeeList(states: _feesFor(_me))],
                    ),
                  if (widget.role == 'student')
                    _section(
                      'Parents qui suivent mon école',
                      rows('school_parent_links')
                          .where((r) => r['status'] == 'accepted')
                          .toList(),
                      label: (r) =>
                          '${_name(r['parent_id'])} · ${parentRelations[r['relation']]}',
                    ),
                  if (_teacher)
                    _section(
                      'Parents de mes élèves',
                      rows('school_parent_links')
                          .where(
                            (r) =>
                                r['status'] == 'accepted' &&
                                r['parent_id'] != supabase.auth.currentUser?.id,
                          )
                          .toList(),
                      label: (r) =>
                          '${_name(r['parent_id'])} · ${parentRelations[r['relation']]} de ${_name(r['student_id'])}',
                    ),
                  if (_admin) ...[
                    _section(
                      'Frais scolaires',
                      rows('school_fees')
                          .where((r) => r['cancelled_at'] == null)
                          .toList(),
                      add: _createFee,
                      tap: _openFee,
                      label: (r) =>
                          '${r['title']} · ${money(num.parse(r['amount'].toString()), r['currency'])} · ${options('school_classes')[r['class_id']] ?? 'Toute l’école'} · avant le ${feeDay(r['due_on'])}',
                    ),
                    _section(
                      'Demandes',
                      rows('school_membership_requests')
                          .where((r) => r['status'] == 'pending')
                          .toList(),
                      tap: _review,
                      label: (r) =>
                          '${_name(r['user_id'])} · ${options('school_classes')[r['class_id']] ?? ''}',
                    ),
                    _section(
                      'Parents à valider',
                      rows('school_parent_links')
                          .where((r) => r['status'] == 'pending')
                          .toList(),
                      tap: _reviewChild,
                      label: (r) =>
                          '${_name(r['parent_id'])} · ${parentRelations[r['relation']]} de ${r['child_name']} ${r['child_class'] ?? ''}',
                    ),
                    _section(
                      'Parents reliés',
                      rows('school_parent_links')
                          .where((r) => r['status'] == 'accepted')
                          .toList(),
                      tap: _removeChild,
                      label: (r) =>
                          '${_name(r['parent_id'])} · ${parentRelations[r['relation']]} de ${_name(r['student_id'])}',
                    ),
                    _section(
                      'Années',
                      rows('school_years'),
                      tap: (r) => _change('school_years', r, 'Année', [
                        SchoolField('name', 'Nom', initial: _label(r)),
                        SchoolField(
                          'starts_on',
                          'Début',
                          kind: FieldKind.day,
                          initial: '${r['starts_on']}',
                        ),
                        SchoolField(
                          'ends_on',
                          'Fin',
                          kind: FieldKind.day,
                          initial: '${r['ends_on']}',
                        ),
                      ]),
                      add: () => _insert('school_years', 'Année', const [
                        SchoolField('name', 'Nom'),
                        SchoolField('starts_on', 'Début', kind: FieldKind.day),
                        SchoolField('ends_on', 'Fin', kind: FieldKind.day),
                      ]),
                    ),
                    _section(
                      'Périodes',
                      rows('school_terms'),
                      tap: (r) => _change('school_terms', r, 'Période', [
                        SchoolField('name', 'Nom', initial: _label(r)),
                        SchoolField(
                          'starts_on',
                          'Début',
                          kind: FieldKind.day,
                          initial: '${r['starts_on']}',
                        ),
                        SchoolField(
                          'ends_on',
                          'Fin',
                          kind: FieldKind.day,
                          initial: '${r['ends_on']}',
                        ),
                      ]),
                      add: () => _insert('school_terms', 'Période', [
                        SchoolField(
                          'year_id',
                          'Année',
                          options: options('school_years'),
                        ),
                        const SchoolField('name', 'Nom'),
                        const SchoolField(
                          'starts_on',
                          'Début',
                          kind: FieldKind.day,
                        ),
                        const SchoolField(
                          'ends_on',
                          'Fin',
                          kind: FieldKind.day,
                        ),
                      ]),
                    ),
                    _section(
                      'Classes',
                      _classes,
                      tap: (r) => _change('school_classes', r, 'Classe', [
                        SchoolField('name', 'Nom', initial: _label(r)),
                      ]),
                      add: () => _insert('school_classes', 'Classe', [
                        SchoolField(
                          'year_id',
                          'Année',
                          options: options('school_years'),
                        ),
                        const SchoolField('name', 'Nom'),
                      ]),
                    ),
                    _section(
                      'Matières',
                      rows('school_subjects'),
                      tap: (r) => _change('school_subjects', r, 'Matière', [
                        SchoolField('name', 'Nom', initial: _label(r)),
                      ]),
                      add: () => _insert('school_subjects', 'Matière', const [
                        SchoolField('name', 'Nom'),
                      ]),
                    ),
                    _section(
                      'Affectations',
                      rows('school_teacher_assignments'),
                      tap: (r) => _change(
                        'school_teacher_assignments',
                        r,
                        'Affectation',
                        const [],
                        key: {
                          for (final k in ['class_id', 'subject_id', 'user_id'])
                            k: r[k],
                        },
                      ),
                      label: (r) =>
                          '${_name(r['user_id'])} · ${options('school_subjects')[r['subject_id']] ?? ''} · ${options('school_classes')[r['class_id']] ?? ''}',
                      add: () => _insert(
                        'school_teacher_assignments',
                        'Affectation',
                        [
                          SchoolField(
                            'class_id',
                            'Classe',
                            options: _classOptions,
                          ),
                          SchoolField(
                            'subject_id',
                            'Matière',
                            options: options('school_subjects'),
                          ),
                          SchoolField(
                            'user_id',
                            'Enseignant',
                            options: {
                              for (final r in rows('school_memberships'))
                                if (r['role'] == 'teacher')
                                  r['user_id'].toString(): _name(r['user_id']),
                            },
                          ),
                        ],
                      ),
                    ),
                    _section(
                      'Paiements',
                      rows('school_payments'),
                      add: _payment,
                      label: (r) => '${r['provider']} · ${r['status']}',
                    ),
                  ],
                ],
              ),
  );
}

/// Une liste qui reste rapide avec des milliers de noms : on y cherche, et
/// seules les lignes visibles sont dessinées.
class _LongList extends StatefulWidget {
  const _LongList({
    required this.title,
    required this.icon,
    required this.color,
    required this.rows,
    required this.label,
    this.tap,
  });
  final String title;
  final IconData icon;
  final Color color;
  final List<SchoolRow> rows;
  final String Function(SchoolRow) label;
  final void Function(SchoolRow)? tap;

  @override
  State<_LongList> createState() => _LongListState();
}

class _LongListState extends State<_LongList> {
  String _query = '';
  late final _named = [for (final r in widget.rows) (widget.label(r), r)];

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final n in _named)
        if (n.$1.toLowerCase().contains(_query.toLowerCase())) n,
    ];
    final search = _named.length > 12;
    return Scaffold(
      appBar: AppBar(title: GlowTitle(widget.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: shown.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) {
                return Column(
                  children: [
                    if (search)
                      TextField(
                        decoration: InputDecoration(
                          hintText: tr('Rechercher'),
                          prefixIcon: const Icon(Icons.search_rounded),
                        ),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    if (shown.isEmpty)
                      GlowRow(
                        icon: widget.icon,
                        color: widget.color,
                        title: 'Rien pour le moment',
                      ),
                  ],
                );
              }
              final (label, row) = shown[i - 1];
              return GlowRow(
                icon: widget.icon,
                color: widget.color,
                title: label,
                onTap: widget.tap == null ? null : () => widget.tap!(row),
              );
            },
          ),
        ),
      ),
    );
  }
}

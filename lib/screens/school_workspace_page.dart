import '../ui.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/calendar.dart';
import '../services/language_service.dart';
import '../services/notice_service.dart';
import '../widgets/fee_list.dart';
import '../widgets/nuit.dart';
import '../widgets/school_orbit.dart';
import '../widgets/school_spaces.dart';
import '../widgets/school_strip.dart';
import '../widgets/student_life.dart';
import 'ai_assistant_page.dart';
import '../widgets/parent_overview.dart';
import '../services/report_pdf.dart';
import '../services/school_photos.dart';
import '../widgets/school_photo.dart';
import '../widgets/school_overview.dart';
import 'chat_page.dart';
import 'contact_pages.dart';
import 'fee_page.dart';
import 'notices_page.dart';
import 'calendar_page.dart';
import 'lesson_page.dart';
import 'school_chat_page.dart';
import 'payment_page.dart';
import 'platform_console_page.dart';
import 'security_page.dart';
import 'school_directory_page.dart';
import 'school_hours_page.dart';
import 'school_levels_page.dart';
import 'school_plan_page.dart';
import 'school_wizard_page.dart';

typedef SchoolRow = Map<String, dynamic>;

String _id(SchoolRow row) => row['id'].toString();
String _label(SchoolRow row) =>
    (row['name'] ?? row['title'] ?? row['display_name'] ?? row['id'])
        .toString();

enum _Kind { text, day, moment, number }

class _Field {
  const _Field(
    this.key,
    this.label, {
    this.options,
    this.optional = false,
    this.initial = '',
    this.kind = _Kind.text,
  });
  final _Kind kind;
  final String key;
  final String label;
  final Map<String, String>? options;
  final bool optional;
  final String initial;
}

Future<Map<String, String>?> _form(
  BuildContext context,
  String title,
  List<_Field> fields,
) {
  return showDialog<Map<String, String>>(
    context: context,
    builder: (_) => _SchoolForm(title: title, fields: fields),
  );
}

class _SchoolForm extends StatefulWidget {
  const _SchoolForm({required this.title, required this.fields});
  final String title;
  final List<_Field> fields;
  @override
  State<_SchoolForm> createState() => _SchoolFormState();
}

class _SchoolFormState extends State<_SchoolForm> {
  final _formKey = GlobalKey<FormState>();
  final _values = <String, String>{};
  final _controllers = <String, TextEditingController>{};
  @override
  void initState() {
    super.initState();
    for (final field in widget.fields) {
      _values[field.key] = field.initial;
      if (field.options == null) {
        _controllers[field.key] = TextEditingController(text: field.initial);
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  bool _dated(_Field field) =>
      field.kind == _Kind.day || field.kind == _Kind.moment;

  /// Le calendrier remplit le champ ; la valeur envoyée garde le format du serveur.
  Future<void> _pickDate(_Field field) async {
    final current =
        DateTime.tryParse(_values[field.key] ?? '')?.toLocal() ??
        DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(current.year - 5),
      lastDate: DateTime(current.year + 6),
    );
    if (day == null || !mounted) return;
    if (field.kind == _Kind.day) {
      _values[field.key] = isoDay(day);
      _controllers[field.key]!.text = shownDay(day);
      return;
    }
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    _values[field.key] = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    ).toUtc().toIso8601String();
    _controllers[field.key]!.text =
        '${shownDay(day)} à ${time.hour} h ${time.minute.toString().padLeft(2, '0')}';
  }

  String? _check(_Field field, String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return field.optional ? null : 'Champ obligatoire';
    if (field.kind == _Kind.number &&
        (num.tryParse(text.replaceAll(',', '.')) ?? -1) < 0) {
      return 'Écrivez un nombre';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(translate(context, widget.title)),
    content: SizedBox(
      width: 420,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in widget.fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: field.options == null
                      ? TextFormField(
                          controller: _controllers[field.key],
                          readOnly: _dated(field),
                          onTap: _dated(field) ? () => _pickDate(field) : null,
                          keyboardType: field.kind == _Kind.number
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                )
                              : null,
                          decoration: InputDecoration(
                            labelText: translate(context, field.label),
                            suffixIcon: _dated(field)
                                ? const Icon(Icons.event_outlined)
                                : null,
                          ),
                          validator: (value) => _check(field, value),
                        )
                      : DropdownButtonFormField<String>(
                          initialValue:
                              field.options!.containsKey(field.initial)
                              ? field.initial
                              : null,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: translate(context, field.label),
                          ),
                          items: [
                            if (field.optional)
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Aucun'),
                              ),
                            for (final entry in field.options!.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(
                                  translate(context, entry.value),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              _values[field.key] = value ?? '',
                          validator: (value) =>
                              !field.optional &&
                                  (value == null || value.isEmpty)
                              ? 'Choisissez une valeur'
                              : null,
                        ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(translate(context, 'Annuler')),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          for (final field in widget.fields) {
            final controller = _controllers[field.key];
            if (controller == null || _dated(field)) continue;
            final text = controller.text.trim();
            _values[field.key] = field.kind == _Kind.number
                ? text.replaceAll(',', '.')
                : text;
          }
          Navigator.pop(context, Map<String, String>.from(_values));
        },
        child: Text(translate(context, 'Valider')),
      ),
    ],
  );
}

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
      final data = await _form(context, 'Demander une adhésion', [
        _Field(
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
    final data = await _form(context, 'Suivre mon enfant', const [
      _Field('name', 'Nom et prénom de l’enfant'),
      _Field('class', 'Sa classe (facultatif)', optional: true),
      _Field('relation', 'Je suis', options: parentRelations),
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
    final data = await _form(context, 'Gérer l’abonnement', [
      _Field(
        'plan',
        'Plan',
        options: {for (final p in plans) _id(p): _label(p)},
        optional: true,
      ),
      const _Field(
        'status',
        'État',
        options: {
          'pending': 'En attente',
          'trial': 'Essai',
          'active': 'Actif',
          'expired': 'Expiré',
        },
      ),
      const _Field('until', 'Date de fin', optional: true, kind: _Kind.moment),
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
          ? Center(child: Text(_error!))
          : ListView(
              padding: EdgeInsets.symmetric(
                horizontal: sideRoom(context),
                vertical: 16,
              ),
              children: [
                if (_memberships.isEmpty && _children.isEmpty && !_platform)
                  NoSchoolCard(onJoin: _openDirectory),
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
                      if (membership || request != null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              membership
                                  ? 'Adhésion validée'
                                  : 'Demande : ${request!['status']}',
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
                        final data = await _form(
                          context,
                          'Demander une adhésion',
                          [
                            _Field(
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
  String get _school => widget.school;
  List<SchoolRow> rows(String table) => _data[table] ?? [];
  Map<String, String> options(String table) => {
    for (final r in rows(table)) _id(r): _label(r),
  };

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
        if (_admin) ...[
          'school_memberships',
          'school_membership_requests',
          'school_teacher_assignments',
          'school_payments',
          'school_subscriptions',
        ],
      ];
      final result = await Future.wait([
        for (final table in tables)
          supabase.from(table).select().eq('school_id', _school),
      ]);
      if (!mounted) return;
      setState(() {
        _data.clear();
        for (var i = 0; i < tables.length; i++) {
          _data[tables[i]] = List<SchoolRow>.from(result[i]);
        }
      });
      await _loadPhotos();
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
      if (ids.isNotEmpty) {
        final profiles = await supabase
            .from('profiles')
            .select('id,display_name')
            .inFilter('id', ids.toList());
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
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Chargement impossible : $e');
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

  Future<void> _insert(
    String table,
    String title,
    List<_Field> fields, {
    SchoolRow extra = const {},
  }) async {
    final data = await _form(context, title, fields);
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
    final data = await _form(context, 'Publier ou préparer un contenu', [
      const _Field(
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
      const _Field('title', 'Titre'),
      const _Field('body', 'Contenu', optional: true),
      _Field(
        'class_id',
        'Classe',
        options: options('school_classes'),
        optional: _admin,
      ),
      _Field(
        'subject_id',
        'Matière',
        options: options('school_subjects'),
        optional: _admin,
      ),
      const _Field('resource_url', 'Lien HTTPS ou document', optional: true),
      const _Field(
        'starts_at',
        'Début du cours',
        optional: true,
        kind: _Kind.moment,
      ),
      const _Field(
        'due_at',
        'À rendre pour',
        optional: true,
        kind: _Kind.moment,
      ),
      const _Field(
        'max_points',
        'Barème du devoir (ex. 20)',
        optional: true,
        kind: _Kind.number,
      ),
      const _Field(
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
        } else if (entry.value.isNotEmpty) {
          values[entry.key] = entry.value;
        }
      }
      await supabase.from('school_items').insert(values);
    });
  }

  Future<void> _review(SchoolRow request) async {
    final data = await _form(context, 'Examiner la demande', const [
      _Field(
        'decision',
        'Décision',
        options: {'accept': 'Accepter', 'refuse': 'Refuser'},
      ),
      _Field(
        'role',
        'Rôle si accepté',
        options: {
          'student': 'Élève',
          'teacher': 'Enseignant',
          'admin': 'Administrateur',
        },
        initial: 'student',
      ),
    ]);
    if (data == null) return;
    await _run(
      () => supabase.rpc(
        'colombe_review_request',
        params: {
          'p_request': _id(request),
          'p_accept': data['decision'] == 'accept',
          'p_role': data['role'],
        },
      ),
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
      for (final r in rows('school_memberships'))
        if (r['role'] == 'student')
          r['user_id'].toString(): _name(r['user_id']),
    };
    final data = await _form(
      context,
      'Vérifiez l’identité du parent avant d’accepter',
      [
        const _Field(
          'decision',
          'Décision',
          options: {'accept': 'Accepter', 'refuse': 'Refuser'},
        ),
        _Field(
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

  Future<void> _contact() async {
    final chosen = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => const FindPeoplePage()),
    );
    if (chosen == null || !mounted) return;
    try {
      final conversation = await supabase.rpc(
        'create_direct_conversation',
        params: {'other_user_id': chosen['id']},
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatPage(
            conversationId: conversation.toString(),
            title: (chosen['display_name'] ?? 'Discussion').toString(),
            counterpartId: chosen['id']?.toString(),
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
    final data = await _form(context, 'Justifier auprès de l’école', const [
      _Field('text', 'Raison de l’absence ou du retard'),
    ]);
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
    final data = await _form(context, 'Demander un frais', [
      const _Field('title', 'Nom (ex. Minerval 2e trimestre)'),
      const _Field('amount', 'Montant par élève', kind: _Kind.number),
      const _Field(
        'currency',
        'Devise',
        options: {
          'USD': 'Dollar américain (USD)',
          'CDF': 'Franc congolais (CDF)',
          'EUR': 'Euro (EUR)',
          'XAF': 'Franc CFA (XAF)',
          'XOF': 'Franc CFA Ouest (XOF)',
          'BIF': 'Franc burundais (BIF)',
          'RWF': 'Franc rwandais (RWF)',
          'ZAR': 'Rand (ZAR)',
        },
        initial: 'USD',
      ),
      _Field(
        'class',
        'Classe (vide = toute l’école)',
        options: options('school_classes'),
        optional: true,
      ),
      const _Field('due', 'À payer avant le', kind: _Kind.day),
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
        builder: (_) => FeePage(
          fee: fee,
          students: _students,
          enrollments: rows('school_enrollments'),
        ),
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
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_label(item)),
        content: SingleChildScrollView(
          child: Text(
            (item['body'] ?? '').toString() +
                (item['resource_url'] == null
                    ? ''
                    : '\n${item['resource_url']}'),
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
          if (_admin || _teacher)
            TextButton(
              onPressed: () => Navigator.pop(context, 'attach'),
              child: const Text('Joindre un fichier'),
            ),
          if (_admin || _teacher)
            TextButton(
              onPressed: () => Navigator.pop(context, 'edit'),
              child: const Text('Modifier'),
            ),
          if (widget.role == 'student' && item['kind'] == 'assignment')
            FilledButton(
              onPressed: () => Navigator.pop(context, 'submit'),
              child: const Text('Répondre'),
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
      final data = await _form(context, 'Modifier le contenu', [
        _Field('title', 'Titre', initial: _label(item)),
        _Field(
          'body',
          'Contenu',
          optional: true,
          initial: (item['body'] ?? '').toString(),
        ),
        _Field(
          'resource_url',
          'Lien HTTPS',
          optional: true,
          initial: (item['resource_url'] ?? '').toString(),
        ),
        _Field(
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
    if (action != 'submit') return;
    final data = await _form(context, 'Réponse au devoir', const [
      _Field('answer', 'Réponse'),
    ]);
    if (data == null) return;
    final existing = rows('school_submissions')
        .where(
          (r) =>
              r['item_id'] == _id(item) &&
              r['student_id'] == supabase.auth.currentUser!.id,
        )
        .firstOrNull;
    await _run(() async {
      if (existing != null) {
        await supabase
            .from('school_submissions')
            .update({'answer': data['answer']})
            .eq('id', _id(existing))
            .select()
            .single();
      } else {
        await supabase.from('school_submissions').insert({
          'school_id': _school,
          'item_id': _id(item),
          'student_id': supabase.auth.currentUser!.id,
          'answer': data['answer'],
        });
      }
      // Le rappel de ce devoir n'est plus utile.
      NoticeService.soon();
    });
  }

  Future<void> _grade(SchoolRow submission) async {
    final data = await _form(context, 'Corriger la remise', const [
      _Field('score', 'Note', kind: _Kind.number),
      _Field('feedback', 'Commentaire', optional: true),
    ]);
    if (data == null) return;
    await _run(
      () => supabase.rpc(
        'colombe_grade',
        params: {
          'p_submission': _id(submission),
          'p_score': num.parse(data['score']!),
          'p_feedback': data['feedback'],
        },
      ),
    );
  }

  Future<void> _payment() async {
    final plans = List<SchoolRow>.from(
      await supabase.from('school_plans').select().eq('enabled', true),
    );
    if (!mounted) return;
    final data = await _form(context, 'Demander une facture', [
      _Field(
        'plan',
        'Plan',
        options: {
          for (final p in plans)
            _id(
              p,
            ): '${_label(p)} · ${markLabel((num.tryParse('${p['amount_minor']}') ?? 0) / 100)} ${p['currency']}',
        },
      ),
      const _Field(
        'provider',
        'Moyen',
        options: {
          'orange_money': 'Orange Money',
          'airtel_money': 'Airtel Money',
          'mpesa': 'M-Pesa',
          'card': 'Carte',
        },
      ),
    ]);
    if (data == null) return;
    await _run(() async {
      final payment = await supabase.rpc(
        'colombe_request_payment',
        params: {
          'p_school': _school,
          'p_plan': data['plan'],
          'p_provider': data['provider'],
        },
      );
      try {
        final result = await supabase.functions.invoke(
          'colombe-payment-checkout',
          body: {'payment_id': payment},
        );
        final url = Uri.tryParse(
          (result.data as Map)['checkout_url'].toString(),
        );
        if (url != null && url.scheme == 'https') {
          await launchUrl(url, mode: LaunchMode.externalApplication);
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Demande enregistrée. Le prestataire de test doit être configuré.',
              ),
            ),
          );
        }
      }
    });
  }

  Map<String, String> get _students => {
    for (final r in rows('school_enrollments'))
      r['user_id'].toString():
          _names[r['user_id'].toString()] ?? r['user_id'].toString(),
  };

  Future<void> _attendance() =>
      _insert('school_attendance', 'Enregistrer une présence', [
        _Field('class_id', 'Classe', options: options('school_classes')),
        _Field('student_id', 'Élève', options: _students),
        const _Field('day', 'Date', kind: _Kind.day),
        const _Field(
          'status',
          'Présence',
          options: {'present': 'Présent', 'absent': 'Absent', 'late': 'Retard'},
        ),
        const _Field('justification', 'Justification', optional: true),
      ]);

  Future<void> _report() async {
    final data = await _form(context, 'Valider et publier un bulletin', [
      _Field('class', 'Classe', options: options('school_classes')),
      _Field('student', 'Élève', options: _students),
      _Field('term', 'Période', options: options('school_terms')),
    ]);
    if (data == null) return;
    await _run(
      () => supabase.rpc(
        'colombe_publish_report',
        params: {
          'p_school': _school,
          'p_class': data['class'],
          'p_student': data['student'],
          'p_term': data['term'],
        },
      ),
    );
  }

  String _day(Object? value) {
    final day = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return day == null ? '' : '${day.day}/${day.month}/${day.year}';
  }

  Future<void> _exportReport(SchoolRow report) async {
    try {
      final path =
          report['photo_path']?.toString() ??
          _photos[report['student_id'].toString()];
      Uint8List? photo;
      try {
        if (path != null) photo = await SchoolPhotos.load(path);
      } catch (_) {
        // Le bulletin sort quand même, avec un cadre vide.
      }
      final bytes = await compute(
        reportPdf,
        ReportSheet(
          school: widget.name,
          student: _name(report['student_id']),
          klass: options('school_classes')[report['class_id'].toString()] ?? '',
          term: options('school_terms')[report['term_id'].toString()] ?? '',
          summary: (report['summary'] ?? '').toString(),
          validated: _day(report['validated_at']),
          signed: report['signed_at'] == null
              ? null
              : '${_name(report['signed_by'])}, le ${_day(report['signed_at'])}',
          photo: photo,
        ),
      );
      await FilePicker.saveFile(
        fileName: 'bulletin-COLOMBE.pdf',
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
        for (final row in data)
          ListTile(
            title: Text(label?.call(row) ?? _label(row)),
            onTap: tap == null ? null : () => tap(row),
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
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: GlowTitle(title)),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (data.isEmpty)
                  GlowRow(
                    icon: _sectionIcon(title),
                    color: color,
                    title: 'Rien pour le moment',
                  ),
                for (final row in data)
                  GlowRow(
                    icon: _sectionIcon(title),
                    color: color,
                    title: label?.call(row) ?? _label(row),
                    onTap: tap == null ? null : () => tap(row),
                  ),
              ],
            ),
          ),
        ),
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
    photoFor: (report) =>
        report['photo_path']?.toString() ??
        _photos[report['student_id'].toString()],
  );

  List<SchoolRow> _of(String table, String student) =>
      rows(table).where((r) => r['student_id'] == student).toList();

  void _openStudent(SchoolRow enrollment) {
    final id = enrollment['user_id'].toString();
    final attendance = _of('school_attendance', id);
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
            submissions: _of('school_submissions', id),
            attendance: attendance,
            now: DateTime.now(),
            onAttendance: () => _show(
              'Présences · ${_name(id)}',
              AttendanceView(attendance: attendance, now: DateTime.now()),
            ),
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
    rows('school_enrollments'),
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
        classes: {
          for (final r in rows('school_classes')) '${r['id']}': '${r['name']}',
        },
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
                icon: Icons.groups_rounded,
                color: Nuit.cyan,
                title: 'Personnel',
                subtitle: 'Rôles et accès',
                onTap: () => _openList(
                  'Personnel de l’école',
                  rows('school_memberships')
                      .where(
                        (r) => r['role'] == 'admin' || r['role'] == 'teacher',
                      )
                      .toList(),
                  Nuit.cyan,
                  label: (r) =>
                      '${_name(r['user_id'])} · ${r['role'] == 'admin' ? 'Direction' : 'Enseignant'}',
                ),
              ),
              GlowTile(
                icon: Icons.schedule_rounded,
                color: Nuit.bleu,
                title: 'Horaires',
                subtitle: 'Début, récréation, fin',
                onTap: _hours,
              ),
              GlowTile(
                icon: Icons.payments_rounded,
                color: Nuit.vert,
                title: 'Créer un frais',
                onTap: _createFee,
              ),
              GlowTile(
                icon: Icons.account_balance_wallet_rounded,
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
              onTap: _attendance,
            ),
            GlowTile(
              icon: Icons.videocam_rounded,
              color: Nuit.rouge,
              title: 'Cours',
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
                rows('school_classes'),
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
            GlowTile(
              icon: Icons.videocam_rounded,
              color: Nuit.rose,
              title: 'Mes cours',
              subtitle: '${upcoming.length} à venir',
              onTap: () => _show('Cours en ligne', _courses()),
            ),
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
              icon: Icons.forum_rounded,
              color: Nuit.cyan,
              title: 'Ma classe',
              onTap: () => _openList(
                'Ma classe',
                rows('school_classes'),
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
              ? Center(child: Text(_error!))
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
        ? Center(child: Text(_error!))
        : _photoGate() ??
              ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  SchoolToday(_school),
                  if (widget.role == 'student') _studentOverview(),
                  if (_admin || _teacher) _staffSpace(),
                  if (_parentOnly || _myChildren.isNotEmpty)
                    ParentOverview(
                      links: _myChildren,
                      classes: rows('school_classes'),
                      enrollments: rows('school_enrollments'),
                      items: rows('school_items'),
                      submissions: rows('school_submissions'),
                      attendance: rows('school_attendance'),
                      reports: rows('school_report_cards'),
                      terms: rows('school_terms'),
                      fees: rows('school_fees'),
                      feePayments: rows('school_fee_payments'),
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
                      onDaysChanged: (days) =>
                          setState(() => _overviewDays = days),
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
                      rows('school_items'),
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
                            (r['answer'] ?? '').toString() +
                            (r['score'] == null ? '' : ' · ${r['score']}'),
                      ),
                      _section(
                        'Bulletins',
                        rows('school_report_cards'),
                        add: _admin ? _report : null,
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
                      children: [
                        FeeList(
                          states: feesOf(
                            supabase.auth.currentUser!.id,
                            fees: rows('school_fees'),
                            payments: rows('school_fee_payments'),
                            enrollments: rows('school_enrollments'),
                            now: DateTime.now(),
                          ),
                        ),
                      ],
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
                      rows('school_membership_requests'),
                      tap: _review,
                      label: (r) =>
                          '${_names[r['user_id'].toString()] ?? r['user_id'].toString()} · ${r['status']}',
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
                      add: () => _insert('school_years', 'Année', const [
                        _Field('name', 'Nom'),
                        _Field('starts_on', 'Début', kind: _Kind.day),
                        _Field('ends_on', 'Fin', kind: _Kind.day),
                      ]),
                    ),
                    _section(
                      'Périodes',
                      rows('school_terms'),
                      add: () => _insert('school_terms', 'Période', [
                        _Field(
                          'year_id',
                          'Année',
                          options: options('school_years'),
                        ),
                        const _Field('name', 'Nom'),
                        const _Field('starts_on', 'Début', kind: _Kind.day),
                        const _Field('ends_on', 'Fin', kind: _Kind.day),
                      ]),
                    ),
                    _section(
                      'Classes',
                      rows('school_classes'),
                      add: () => _insert('school_classes', 'Classe', [
                        _Field(
                          'year_id',
                          'Année',
                          options: options('school_years'),
                        ),
                        const _Field('name', 'Nom'),
                      ]),
                    ),
                    _section(
                      'Matières',
                      rows('school_subjects'),
                      add: () => _insert('school_subjects', 'Matière', const [
                        _Field('name', 'Nom'),
                      ]),
                    ),
                    _section(
                      'Membres',
                      rows('school_memberships'),
                      label: (r) =>
                          '${_name(r['user_id'])} · ${const {'admin': 'Administrateur', 'teacher': 'Enseignant', 'student': 'Élève', 'parent': 'Parent'}[r['role']] ?? r['role']}',
                    ),
                    _section(
                      'Inscriptions en classe',
                      rows('school_enrollments'),
                      label: (r) =>
                          '${_name(r['user_id'])} · ${options('school_classes')[r['class_id']] ?? r['class_id']}',
                      add: () => _insert('school_enrollments', 'Inscription', [
                        _Field(
                          'class_id',
                          'Classe',
                          options: options('school_classes'),
                        ),
                        _Field(
                          'user_id',
                          'Élève',
                          options: {
                            for (final r in rows('school_memberships'))
                              if (r['role'] == 'student')
                                r['user_id'].toString(): _name(r['user_id']),
                          },
                        ),
                      ]),
                    ),
                    _section(
                      'Affectations',
                      rows('school_teacher_assignments'),
                      label: (r) =>
                          '${_name(r['user_id'])} · ${options('school_classes')[r['class_id']] ?? r['class_id']}',
                      add: () => _insert(
                        'school_teacher_assignments',
                        'Affectation',
                        [
                          _Field(
                            'class_id',
                            'Classe',
                            options: options('school_classes'),
                          ),
                          _Field(
                            'subject_id',
                            'Matière',
                            options: options('school_subjects'),
                          ),
                          _Field(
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

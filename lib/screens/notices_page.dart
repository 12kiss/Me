import 'dart:async';

import 'package:intl/intl.dart';

import '../ui.dart';

import '../config/supabase_config.dart';
import '../services/notice_service.dart';
import 'chat_page.dart';
import 'community_pages.dart';
import 'contact_pages.dart';
import 'calendar_page.dart';
import 'content_pages.dart';
import 'platform_console_page.dart';
import 'pro_page.dart';
import 'school_chat_page.dart';
import 'school_workspace_page.dart';

const _icons = {
  'messages': Icons.chat_bubble_outline_rounded,
  'groups': Icons.groups_outlined,
  'courses': Icons.menu_book_outlined,
  'homework': Icons.assignment_outlined,
  'school': Icons.school_outlined,
  'agenda': Icons.event_outlined,
  'fees': Icons.payments_outlined,
  'requests': Icons.person_add_alt_1_outlined,
  'calls': Icons.phone_missed_outlined,
};

/// Ouvre l'endroit dont parle une notification.
Future<void> openNotice(
  BuildContext context,
  Map<String, dynamic> target,
) async {
  Future<void> push(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  final conversation = target['conversation']?.toString();
  final school = target['school']?.toString();
  switch (target['page']) {
    case 'chat' when conversation != null:
      if (NoticeService.openChat == 'chat:$conversation') return;
      var name = target['title']?.toString() ?? 'Discussion';
      final person = target['person']?.toString();
      if (person != null && target['title'] == null) {
        final row = await supabase
            .from('profiles')
            .select('display_name')
            .eq('id', person)
            .maybeSingle();
        name = row?['display_name']?.toString() ?? name;
        if (!context.mounted) return;
      }
      await push(
        ChatPage(
          conversationId: conversation,
          title: name,
          isGroup: target['group'] == true,
          counterpartId: person,
        ),
      );
    case 'class' when conversation != null && school != null:
      if (NoticeService.openChat == 'class:$conversation') return;
      await push(
        SchoolChatPage(
          school: school,
          classId: conversation,
          title: target['title']?.toString() ?? 'Classe',
        ),
      );
    case 'community' when target['community'] != null:
      await push(CommunityPage(id: target['community'].toString()));
    case 'school' when school != null:
      await openSchool(context, school);
    case 'agenda':
      await push(const CalendarPage());
    case 'library':
      await push(const LearningResourcesPage());
    case 'requests':
      await push(const ContactRequestsPage());
    case 'console':
      await push(const PlatformConsolePage());
    case 'profile':
      await push(const ProPage());
  }
}

/// Cloche avec le nombre de notifications non lues.
class NoticeBell extends StatelessWidget {
  const NoticeBell({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: NoticeService.unread,
    builder: (context, count, _) => IconButton(
      tooltip: tr('Notifications'),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const NoticesPage()),
      ),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(count > 99 ? '99+' : '$count'),
        child: const Icon(Icons.notifications_outlined),
      ),
    ),
  );
}

class NoticesPage extends StatefulWidget {
  const NoticesPage({
    super.key,
    this.load = NoticeService.list,
    this.markRead = NoticeService.markRead,
    this.open = openNotice,
  });
  final Future<List<Map<String, dynamic>>> Function() load;
  final Future<void> Function([List<int>? ids]) markRead;
  final Future<void> Function(BuildContext, Map<String, dynamic>) open;

  @override
  State<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends State<NoticesPage> {
  List<Map<String, dynamic>>? _rows;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    NoticeService.unread.addListener(_load);
  }

  @override
  void dispose() {
    NoticeService.unread.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.load();
      if (mounted) {
        setState(() {
          _rows = rows;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _read([List<int>? ids]) async {
    setState(() {
      for (final row in _rows ?? const <Map<String, dynamic>>[]) {
        if (ids == null || ids.contains(row['id'])) {
          row['read_at'] ??= DateTime.now().toIso8601String();
        }
      }
    });
    try {
      await widget.markRead(ids);
    } catch (_) {
      // Elle redeviendra non lue si le serveur n'a pas répondu.
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (rows?.any((r) => r['read_at'] == null) ?? false)
            IconButton(
              tooltip: tr('Tout marquer comme lu'),
              onPressed: _read,
              icon: const Icon(Icons.done_all_rounded),
            ),
          IconButton(
            tooltip: tr('Réglages des notifications'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const NoticeSettingsPage()),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: rows == null
          ? Center(
              child: _failed
                  ? FilledButton(
                      onPressed: _load,
                      child: const Text('Réessayer'),
                    )
                  : const CircularProgressIndicator(),
            )
          : rows.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Aucune notification. Les devoirs, cours, absences, frais et demandes apparaîtront ici.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final fresh = row['read_at'] == null;
                  final at = DateTime.tryParse(row['created_at'].toString())
                      ?.toLocal();
                  return ListTile(
                    leading: CircleAvatar(
                      child: Icon(
                        _icons[row['kind']] ?? Icons.notifications_outlined,
                      ),
                    ),
                    title: Text(
                      row['title'].toString(),
                      style: TextStyle(
                        fontWeight: fresh ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    subtitle: Text(
                      [
                        if (row['body'].toString().isNotEmpty) row['body'],
                        if (at != null)
                          DateFormat("dd/MM 'à' HH:mm").format(at),
                      ].join('\n'),
                    ),
                    trailing: fresh
                        ? Icon(
                            Icons.circle,
                            size: 12,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                    onTap: () async {
                      if (fresh) unawaited(_read([row['id'] as int]));
                      await widget.open(
                        context,
                        Map<String, dynamic>.from(
                          (row['target'] as Map?) ?? {},
                        ),
                      );
                    },
                  );
                },
              ),
            ),
    );
  }
}

class NoticeSettingsPage extends StatefulWidget {
  const NoticeSettingsPage({super.key});
  @override
  State<NoticeSettingsPage> createState() => _NoticeSettingsPageState();
}

class _NoticeSettingsPageState extends State<NoticeSettingsPage> {
  Set<String>? _off;
  ({bool allowed, bool exact})? _permissions;
  String? _error;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // On revient des réglages d'Android : l'état a pu changer.
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_check()));
    unawaited(_load());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final permissions = await NoticeService.permissions();
      if (mounted) setState(() => _permissions = permissions);
    } catch (_) {
      // Les choix restent modifiables sans connaître l'autorisation.
    }
  }

  Future<void> _load() async {
    unawaited(_check());
    try {
      final settings = await NoticeService.settings();
      if (mounted) setState(() => _off = settings.off);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Réglages indisponibles sans connexion.');
      }
    }
  }

  Future<void> _set(String kind, bool on) async {
    final before = _off!;
    final next = {...before};
    on ? next.remove(kind) : next.add(kind);
    setState(() => _off = next);
    try {
      await NoticeService.save(next);
    } catch (_) {
      if (!mounted) return;
      setState(() => _off = before);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Réglage non enregistré. Réessayez.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final off = _off, permissions = _permissions;
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages des notifications')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (!NoticeService.supported)
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Version navigateur'),
                subtitle: Text(
                  'Les notifications s’affichent seulement dans COLOMBE. Installez l’application pour les recevoir sur l’appareil.',
                ),
              ),
            ),
          if (permissions != null && !permissions.allowed)
            Card(
              child: ListTile(
                leading: const Icon(Icons.notifications_off_outlined),
                title: const Text('Les notifications sont bloquées'),
                subtitle: const Text('Touchez ici pour les autoriser.'),
                onTap: () async {
                  await NoticeService.allow();
                  await _check();
                },
              ),
            ),
          if (permissions != null && permissions.allowed && !permissions.exact)
            Card(
              child: ListTile(
                leading: const Icon(Icons.alarm_outlined),
                title: const Text('Rappels à l’heure exacte'),
                subtitle: const Text(
                  'Sans cette autorisation, un rappel de cours peut arriver en retard. Touchez ici pour l’activer.',
                ),
                onTap: () async {
                  await NoticeService.allowExact();
                  await _check();
                },
              ),
            ),
          if (_error != null) Text(_error!),
          if (off == null && _error == null)
            const Center(child: CircularProgressIndicator()),
          if (off != null) ...[
            for (final kind in noticeKinds.entries)
              if (kind.key != 'requests' && kind.key != 'calls')
                SwitchListTile(
                  secondary: Icon(_icons[kind.key]),
                  title: Text(kind.value),
                  value: !off.contains(kind.key),
                  onChanged: (on) => _set(kind.key, on),
                ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.visibility_outlined),
              title: const Text('Montrer le texte des messages'),
              subtitle: const Text(
                'Sinon, la notification dit seulement « Nouveau message ».',
              ),
              value: !off.contains('preview'),
              onChanged: (on) => _set('preview', on),
            ),
            const Text(
              'Les appels, demandes et validations arrivent toujours. Pour un groupe trop bavard, ouvrez-le et choisissez « Couper les notifications ».',
              style: TextStyle(fontSize: 13),
            ),
            if (NoticeService.supported) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: NoticeService.test,
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Envoyer un essai'),
              ),
              if (Theme.of(context).platform == TargetPlatform.android)
                OutlinedButton.icon(
                  onPressed: NoticeService.allowFullScreen,
                  icon: const Icon(Icons.phone_in_talk_outlined),
                  label: const Text('Afficher les appels en plein écran'),
                ),
              const SizedBox(height: 12),
              const Text(
                'Quand COLOMBE est fermée, les messages et appels arrivent tout de suite si le téléphone a les services Google. Sinon, il vérifie environ toutes les 15 minutes. S’il y a du retard : Réglages du téléphone > Applications > COLOMBE > Batterie > Sans restriction.',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

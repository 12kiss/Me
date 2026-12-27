import '../ui.dart';

import '../config/supabase_config.dart';
import '../services/chat_service.dart';
import '../services/contact_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_avatar.dart';
import 'private_chat.dart';

/// Liste avec recherche. Une seule personne, ou plusieurs avec des cases à cocher.
class PeoplePickerPage extends StatefulWidget {
  const PeoplePickerPage({
    super.key,
    required this.title,
    required this.load,
    this.multiple = false,
    this.action = 'Continuer',
    this.empty = 'Aucune personne disponible.',
  });
  final String title;
  final Future<List<Map<String, dynamic>>> Function() load;
  final bool multiple;
  final String action;
  final String empty;

  @override
  State<PeoplePickerPage> createState() => _PeoplePickerPageState();
}

class _PeoplePickerPageState extends State<PeoplePickerPage> {
  late Future<List<Map<String, dynamic>>> _people = widget.load();
  final Map<String, Map<String, dynamic>> _chosen = {};
  String _query = '';

  bool _matches(Map<String, dynamic> person) {
    final query = _query.trim().toLowerCase().replaceFirst('@', '');
    return query.isEmpty ||
        '${person['display_name']} ${person['username'] ?? ''}'
            .toLowerCase()
            .contains(query);
  }

  void _tap(Map<String, dynamic> person) {
    if (!widget.multiple) {
      Navigator.pop(context, [person]);
      return;
    }
    final id = person['id'].toString();
    setState(
      () => _chosen.containsKey(id) ? _chosen.remove(id) : _chosen[id] = person,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: TextField(
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              hintText: tr('Nom ou @nom d’utilisateur'),
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _people,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: FilledButton(
                    onPressed: () => setState(() => _people = widget.load()),
                    child: const Text('Réessayer'),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final people = snapshot.data!.where(_matches).toList();
              if (people.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      _query.isEmpty ? widget.empty : 'Personne ne correspond.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return ListView.builder(
                itemCount: people.length,
                itemBuilder: (context, index) {
                  final person = people[index];
                  final name = person['display_name']?.toString() ?? 'Membre';
                  final username = person['username']?.toString();
                  return ListTile(
                    leading: ColombeAvatar(
                      name: name,
                      photoUrl: person['avatar_url']?.toString(),
                      design: person['avatar_design'] as int?,
                      radius: 22,
                    ),
                    title: Text.user(name),
                    subtitle: username == null ? null : Text('@$username'),
                    trailing: widget.multiple
                        ? Checkbox(
                            value: _chosen.containsKey(person['id'].toString()),
                            onChanged: (_) => _tap(person),
                          )
                        : null,
                    onTap: () => _tap(person),
                  );
                },
              );
            },
          ),
        ),
        if (widget.multiple)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _chosen.isEmpty
                      ? null
                      : () => Navigator.pop(context, _chosen.values.toList()),
                  child: Text(
                    _chosen.isEmpty
                        ? widget.action
                        : '${widget.action} (${_chosen.length})',
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

Future<String?> askGroupName(
  BuildContext context, {
  String initial = '',
}) async {
  final name = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Nom du groupe'),
      content: TextField(
        controller: name,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: tr('Exemple : Révisions 6e A')),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, name.text),
          child: const Text('Valider'),
        ),
      ],
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => name.dispose());
  final value = result?.trim() ?? '';
  return value.isEmpty ? null : value;
}

class GroupInfoPage extends StatefulWidget {
  const GroupInfoPage({
    super.key,
    required this.conversationId,
    required this.title,
  });
  final String conversationId;
  final String title;

  @override
  State<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends State<GroupInfoPage> {
  late String _title = widget.title;
  List<Map<String, dynamic>>? _members;
  bool _failed = false;
  bool _busy = false;

  String get _me => supabase.auth.currentUser!.id;
  bool get _official => _title == defaultGroupName;
  bool get _admin =>
      _members?.any((m) => m['id'] == _me && m['role'] == 'admin') ?? false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await supabase
          .from('conversation_members')
          .select('user_id, role')
          .eq('conversation_id', widget.conversationId);
      final roles = {
        for (final row in rows) row['user_id'].toString(): row['role'],
      };
      final profiles = await supabase
          .from('profiles')
          .select('id, display_name, avatar_url, avatar_design')
          .inFilter('id', roles.keys.toList())
          .order('display_name');
      if (mounted) {
        setState(() {
          _failed = false;
          _members = [
            for (final profile in profiles)
              {...profile, 'role': roles[profile['id'].toString()]},
          ];
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<bool> _run(Future<void> Function() action, String done) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showMsg(context, done);
      return true;
    } catch (error) {
      if (mounted) {
        showMsg(context, ChatService.groupError(error), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename() async {
    final title = await askGroupName(context, initial: _title);
    if (title == null) return;
    if (await _run(
          () => ChatService.renameGroup(widget.conversationId, title),
          'Groupe renommé.',
        ) &&
        mounted) {
      setState(() => _title = title);
    }
  }

  Future<void> _add() async {
    final present = {for (final m in _members ?? const []) m['id'].toString()};
    final people = await Navigator.push<List<Map<String, dynamic>>>(
      context,
      MaterialPageRoute(
        builder: (_) => PeoplePickerPage(
          title: 'Ajouter des personnes',
          multiple: true,
          action: 'Ajouter',
          empty: 'Tous vos contacts sont déjà dans ce groupe.',
          load: () async => (await ContactService.known())
              .where((p) => !present.contains(p['id'].toString()))
              .toList(),
        ),
      ),
    );
    if (people == null || people.isEmpty) return;
    await _run(
      () => ChatService.addToGroup(widget.conversationId, [
        for (final p in people) p['id'].toString(),
      ]),
      'Personnes ajoutées.',
    );
    await _load();
  }

  Future<void> _leave() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quitter ce groupe ?'),
        content: const Text('Vous ne verrez plus ses messages.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Rester'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitter'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    if (await _run(
          () => ChatService.removeFromGroup(widget.conversationId, _me),
          'Vous avez quitté le groupe.',
        ) &&
        mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_title),
      actions: [
        if (_admin)
          IconButton(
            tooltip: tr('Renommer'),
            onPressed: _busy ? null : _rename,
            icon: const Icon(Icons.edit_outlined),
          ),
      ],
    ),
    body: _failed
        ? Center(
            child: FilledButton(
              onPressed: _load,
              child: const Text('Réessayer'),
            ),
          )
        : _members == null
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            children: [
              ListTile(
                title: Text(
                  _official
                      ? 'Annonces de COLOMBE'
                      : '${_members!.length} membres',
                ),
                subtitle: _official
                    ? const Text(
                        'Seule la direction publie ici. La liste des membres est protégée.',
                      )
                    : null,
              ),
              if (_admin)
                ListTile(
                  leading: const Icon(Icons.person_add_alt_1_outlined),
                  title: const Text('Ajouter des personnes'),
                  onTap: _busy ? null : _add,
                ),
              for (final member in _members!)
                ListTile(
                  leading: ColombeAvatar(
                    name: member['display_name'].toString(),
                    photoUrl: member['avatar_url']?.toString(),
                    design: member['avatar_design'] as int?,
                    radius: 21,
                    opens: true,
                  ),
                  title: Text(
                    member['id'] == _me
                        ? 'Vous'
                        : member['display_name'].toString(),
                  ),
                  subtitle: member['id'] == _me
                      ? (member['role'] == 'admin'
                            ? const Text('Responsable')
                            : null)
                      : Text(
                          member['role'] == 'admin'
                              ? 'Responsable · Écrire en privé'
                              : 'Écrire en privé',
                        ),
                  onTap: member['id'] == _me
                      ? null
                      : () => openPrivateChat(
                          context,
                          userId: member['id'].toString(),
                          name: member['display_name'].toString(),
                        ),
                  trailing: _admin && member['id'] != _me
                      ? PopupMenuButton<String>(
                          onSelected: (action) async {
                            final id = member['id'].toString();
                            await _run(
                              () => action == 'remove'
                                  ? ChatService.removeFromGroup(
                                      widget.conversationId,
                                      id,
                                    )
                                  : ChatService.setGroupRole(
                                      widget.conversationId,
                                      id,
                                      action,
                                    ),
                              'Groupe mis à jour.',
                            );
                            await _load();
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: member['role'] == 'admin'
                                  ? 'member'
                                  : 'admin',
                              child: Text(
                                member['role'] == 'admin'
                                    ? 'Retirer le rôle de responsable'
                                    : 'Nommer responsable',
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'remove',
                              child: Text('Retirer du groupe'),
                            ),
                          ],
                        )
                      : null,
                ),
              if (!_official)
                ListTile(
                  leading: Icon(
                    Icons.logout,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(
                    'Quitter le groupe',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  onTap: _busy ? null : _leave,
                ),
            ],
          ),
  );
}

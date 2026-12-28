import 'dart:async';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/community_service.dart';
import '../services/contact_service.dart';
import '../ui.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/emoji_tray.dart';
import '../widgets/nuit.dart';
import 'chat_page.dart';
import 'group_pages.dart';

Color communityColor(int color) => Nuit.cycle[color % Nuit.cycle.length];

/// L'emblème : un emoji sur la couleur de la communauté.
class CommunityBadge extends StatelessWidget {
  const CommunityBadge(this.community, {super.key, this.size = 52});
  final Community community;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = communityColor(community.color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .3),
        color: color.withValues(alpha: .24),
        border: Border.all(color: color.withValues(alpha: .6)),
      ),
      child: Text.user(
        community.emoji,
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: size * .48, height: 1.15),
      ),
    );
  }
}

/// Lance une action, dit ce qui s'est passé, et rend vrai si c'est fait.
Future<bool> _attempt(
  BuildContext context,
  Future<void> Function() action, [
  String? done,
]) async {
  try {
    await action();
    if (done != null && context.mounted) showMsg(context, done);
    return true;
  } catch (error) {
    if (context.mounted) {
      showMsg(context, CommunityService.friendly(error), isError: true);
    }
    return false;
  }
}

Future<bool> _sure(
  BuildContext context,
  String title,
  String text,
  String action,
) async =>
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

Future<void> _openChat(BuildContext context, String id, String title) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            ChatPage(conversationId: id, title: title, isGroup: true),
      ),
    );

/// Toutes mes communautés.
class CommunitiesPage extends StatefulWidget {
  const CommunitiesPage({super.key, this.service = const CommunityService()});
  final CommunityService service;

  @override
  State<CommunitiesPage> createState() => _CommunitiesPageState();
}

class _CommunitiesPageState extends State<CommunitiesPage> {
  List<Community>? _list;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final found = await widget.service.load();
      if (mounted) {
        setState(() {
          _list = found;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(String id) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CommunityPage(id: id, service: widget.service),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _create() async {
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CommunityEditPage(service: widget.service),
      ),
    );
    if (id == null || !mounted) return;
    await _load();
    if (mounted) await _open(id);
  }

  Future<void> _join() async {
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CommunityJoinPage(service: widget.service),
      ),
    );
    if (!mounted) return;
    await _load();
    if (id != null && mounted) await _open(id);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Scaffold(
      appBar: AppBar(title: const GlowTitle('Communautés', size: 26)),
      body: list == null
          ? Center(
              child: _failed
                  ? TextButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Réessayer'),
                    )
                  : const CircularProgressIndicator(),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                    children: [
                      if (list.isEmpty) ...[
                        const SizedBox(height: 14),
                        const Text(
                          'Un quartier, une paroisse, une équipe, une école : plusieurs groupes au même endroit, avec des annonces que tout le monde reçoit.',
                          style: TextStyle(fontSize: 16, height: 1.45),
                        ),
                        const SizedBox(height: 18),
                      ],
                      for (final c in list)
                        GlowCard(
                          color: communityColor(c.color),
                          onTap: () => _open(c.id),
                          padding: const EdgeInsets.all(13),
                          child: Row(
                            children: [
                              CommunityBadge(c),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text.user(
                                      c.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      '${c.members} membres · ${c.groups.length} groupes',
                                      style: const TextStyle(color: Nuit.soft),
                                    ),
                                  ],
                                ),
                              ),
                              if (c.requests > 0) CountBadge(c.requests),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _create,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Nouvelle communauté'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _join,
                        icon: const Icon(Icons.vpn_key_rounded),
                        label: const Text('Entrer avec un code'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// Une communauté : annonces, événements, groupes et personnes.
class CommunityPage extends StatefulWidget {
  const CommunityPage({
    super.key,
    required this.id,
    this.service = const CommunityService(),
  });
  final String id;
  final CommunityService service;

  @override
  State<CommunityPage> createState() => _CommunityPageState();
}

class _CommunityPageState extends State<CommunityPage> {
  late Community? _c = CommunityService.mine.value
      .where((c) => c.id == widget.id)
      .firstOrNull;
  bool _failed = false, _gone = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final found = (await widget.service.load())
          .where((c) => c.id == widget.id)
          .firstOrNull;
      if (!mounted) return;
      setState(() {
        _c = found;
        _gone = found == null;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _do(Future<void> Function() action, [String? done]) async {
    if (await _attempt(context, action, done)) await _load();
  }

  Future<void> _go(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (mounted) await _load();
  }

  Future<void> _leave(Community c) async {
    if (!await _sure(
      context,
      'Quitter cette communauté ?',
      'Tu ne recevras plus ses annonces. Tu restes dans les groupes où tu es déjà.',
      'Quitter',
    )) {
      return;
    }
    if (!mounted) return;
    if (await _attempt(context, () => widget.service.leave(c.id)) && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _delete(Community c) async {
    if (!await _sure(
      context,
      'Supprimer cette communauté ?',
      'Les annonces et les événements disparaissent pour tout le monde. Les groupes restent. On ne peut pas revenir en arrière.',
      'Supprimer',
    )) {
      return;
    }
    if (!mounted) return;
    if (await _attempt(context, () => widget.service.delete(c.id)) && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _addGroup(Community c) async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.group_add_rounded),
              title: const Text('Créer un groupe ouvert'),
              subtitle: const Text('Chaque membre peut y entrer seul'),
              onTap: () => Navigator.pop(context, 0),
            ),
            ListTile(
              leading: const Icon(Icons.lock_outline_rounded),
              title: const Text('Créer un groupe fermé'),
              subtitle: const Text('Un responsable ajoute les personnes'),
              onTap: () => Navigator.pop(context, 1),
            ),
            ListTile(
              leading: const Icon(Icons.link_rounded),
              title: const Text('Rattacher un de mes groupes'),
              subtitle: const Text(
                'Ses membres entrent aussi dans la communauté',
              ),
              onTap: () => Navigator.pop(context, 2),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice < 2) {
      final title = await askGroupName(context);
      if (title == null || !mounted) return;
      return _do(
        () => widget.service.addGroup(c.id, title, choice == 0),
        'Groupe ajouté.',
      );
    }
    List<({String id, String title})> groups;
    try {
      final present = {for (final g in c.groups) g.id, c.announce};
      groups = (await widget.service.myGroups())
          .where((g) => !present.contains(g.id))
          .toList();
    } catch (error) {
      if (mounted) {
        showMsg(context, CommunityService.friendly(error), isError: true);
      }
      return;
    }
    if (!mounted) return;
    if (groups.isEmpty) {
      return showMsg(context, 'Tu n’es responsable d’aucun autre groupe.');
    }
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final g in groups)
              ListTile(
                leading: const Icon(Icons.groups_rounded),
                title: Text.user(g.title),
                onTap: () => Navigator.pop(context, g.id),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    await _do(
      () => widget.service.linkGroup(c.id, chosen, true),
      'Groupe ajouté.',
    );
  }

  Future<void> _openGroup(CommunityGroup g) async {
    if (!g.joined) {
      if (!g.open && !(_c?.admin ?? false)) {
        return showMsg(
          context,
          'Groupe fermé : demande à un responsable de t’ajouter.',
        );
      }
      if (!await _attempt(context, () => widget.service.enterGroup(g.id))) {
        return;
      }
      if (!mounted) return;
    }
    await _openChat(context, g.id, g.title);
    if (mounted) await _load();
  }

  Future<void> _invite(Community c) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Code pour entrer',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            SelectableText(
              c.codeText,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 30,
                letterSpacing: 2,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              c.approval
                  ? 'La personne écrit ce code dans Communautés. Un responsable accepte ensuite sa demande.'
                  : 'La personne écrit ce code dans Communautés et entre tout de suite.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Nuit.soft),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: c.codeText));
                if (sheet.mounted) Navigator.pop(sheet);
                if (mounted) showMsg(context, 'Code copié.');
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copier le code'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                final words =
                    '${c.name}\n${tr('Entre dans notre communauté COLOMBE avec ce code :')} ${c.codeText}\nhttps://colombeapp.com/app/';
                Navigator.pop(sheet);
                unawaited(
                  launchUrl(
                    Uri.https('wa.me', '/', {'text': words}),
                    mode: LaunchMode.externalApplication,
                  ),
                );
              },
              icon: const Icon(Icons.share_rounded),
              label: const Text('Inviter par WhatsApp'),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(sheet);
                await _do(
                  () => widget.service.newCode(c.id),
                  'Nouveau code. L’ancien ne marche plus.',
                );
              },
              child: const Text('Changer le code'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _head(Community c) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.alphaBlend(
            communityColor(c.color).withValues(alpha: .34),
            Nuit.card,
          ),
          Nuit.card,
        ],
      ),
      border: Border.all(color: Nuit.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CommunityBadge(c, size: 66),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.user(
                    c.name,
                    style: const TextStyle(
                      fontSize: 22,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text('${c.members} membres'),
                  if (c.school != null)
                    Text.user(
                      '🏫 ${c.school}',
                      style: const TextStyle(color: Nuit.soft),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (c.about.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text.user(c.about, style: const TextStyle(height: 1.4)),
        ],
        if (c.rules.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              backgroundColor: Colors.transparent,
              collapsedBackgroundColor: Colors.transparent,
              shape: const Border(),
              collapsedShape: const Border(),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 6),
              expandedAlignment: Alignment.topLeft,
              title: const Text(
                'Règles de la communauté',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              children: [Text.user(c.rules)],
            ),
          ),
      ],
    ),
  );

  Widget _event(Community c, CommunityEvent e) {
    final words = MaterialLocalizations.of(context);
    final hour =
        '${e.at.hour.toString().padLeft(2, '0')}:${e.at.minute.toString().padLeft(2, '0')}';
    return GlowCard(
      color: Nuit.vert,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.user(
                      e.title,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text.user(
                      [
                        '${words.formatMediumDate(e.at)} · $hour',
                        if (e.place.isNotEmpty) e.place,
                      ].join(' · '),
                      style: const TextStyle(color: Nuit.soft),
                    ),
                    if (e.details.isNotEmpty) Text.user(e.details),
                  ],
                ),
              ),
              if (c.admin)
                IconButton(
                  tooltip: tr('Supprimer'),
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () async {
                    if (await _sure(
                      context,
                      'Supprimer cet événement ?',
                      'Il disparaît pour tout le monde.',
                      'Supprimer',
                    )) {
                      await _do(() => widget.service.removeEvent(e.id));
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (key, label, count) in [
                ('yes', 'Je viens', e.yes),
                ('maybe', 'Peut-être', e.maybe),
                ('no', 'Non', 0),
              ])
                ChoiceChip(
                  selected: e.mine == key,
                  label: Text(count > 0 ? '$label ($count)' : label),
                  onSelected: (_) => _do(() => widget.service.going(e.id, key)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: _gone
              ? const Text('Tu n’es plus dans cette communauté.')
              : _failed
              ? TextButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Réessayer'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (c.admin)
            IconButton(
              tooltip: tr('Inviter'),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              onPressed: () => _invite(c),
            ),
          PopupMenuButton<VoidCallback>(
            tooltip: tr('Plus'),
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              if (c.admin)
                PopupMenuItem(
                  value: () => _go(
                    CommunityEditPage(community: c, service: widget.service),
                  ),
                  child: const Text('Modifier'),
                ),
              PopupMenuItem(
                value: () => _leave(c),
                child: const Text('Quitter'),
              ),
              if (c.owner)
                PopupMenuItem(
                  value: () => _delete(c),
                  child: const Text('Supprimer'),
                ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
              children: [
                _head(c),
                const SizedBox(height: 10),
                GlowRow(
                  icon: Icons.campaign_rounded,
                  color: Nuit.orange,
                  title: 'Annonces',
                  subtitle: c.admin
                      ? 'Écris à toute la communauté'
                      : 'Seuls les responsables publient',
                  onTap: () async {
                    await _openChat(context, c.announce, c.name);
                    if (mounted) await _load();
                  },
                ),
                if (c.admin)
                  GlowRow(
                    icon: Icons.people_alt_rounded,
                    color: Nuit.bleu,
                    title: 'Personnes',
                    subtitle: c.requests > 0
                        ? '${c.requests} demandes à traiter'
                        : 'Rôles et accès',
                    onTap: () => _go(
                      CommunityPeoplePage(
                        community: c,
                        service: widget.service,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                _title(
                  'Événements',
                  c.admin
                      ? () => _go(
                          CommunityEventPage(
                            community: c,
                            service: widget.service,
                          ),
                        )
                      : null,
                ),
                if (c.events.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Aucun événement prévu.',
                      style: TextStyle(color: Nuit.soft),
                    ),
                  ),
                for (final e in c.events) _event(c, e),
                const SizedBox(height: 16),
                _title('Groupes', c.admin ? () => _addGroup(c) : null),
                if (c.groups.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Aucun groupe pour le moment.',
                      style: TextStyle(color: Nuit.soft),
                    ),
                  ),
                for (final g in c.groups)
                  GlowCard(
                    color: Nuit.violet,
                    onTap: () => _openGroup(g),
                    child: ListTile(
                      leading: GlowIcon(
                        g.open || g.joined
                            ? Icons.groups_rounded
                            : Icons.lock_outline_rounded,
                        color: Nuit.violet,
                        size: 42,
                      ),
                      title: Text.user(
                        g.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('${g.members} membres'),
                      trailing: c.admin
                          ? IconButton(
                              tooltip: tr('Détacher ce groupe'),
                              icon: const Icon(Icons.link_off_rounded),
                              onPressed: () async {
                                if (await _sure(
                                  context,
                                  'Détacher ce groupe ?',
                                  'Il continue, mais hors de la communauté.',
                                  'Détacher',
                                )) {
                                  await _do(
                                    () => widget.service.unlinkGroup(g.id),
                                  );
                                }
                              },
                            )
                          : g.joined
                          ? const Icon(Icons.chevron_right_rounded)
                          : g.open
                          ? FilledButton.tonal(
                              onPressed: () => _openGroup(g),
                              child: const Text('Entrer'),
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(String title, VoidCallback? add) => Row(
    children: [
      Expanded(child: GlowTitle(title, size: 20)),
      if (add != null)
        TextButton.icon(
          onPressed: add,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Ajouter'),
        ),
    ],
  );
}

/// Entrer avec un code : on voit d'abord où l'on met les pieds.
class CommunityJoinPage extends StatefulWidget {
  const CommunityJoinPage({
    super.key,
    this.code,
    this.service = const CommunityService(),
  });

  /// Déjà connu quand on vient de la recherche.
  final String? code;
  final CommunityService service;

  @override
  State<CommunityJoinPage> createState() => _CommunityJoinPageState();
}

class _CommunityJoinPageState extends State<CommunityJoinPage> {
  late final _code = TextEditingController(text: widget.code);
  CommunityLook? _look;
  String? _note;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.code != null) unawaited(_find());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await action();
    } catch (error) {
      _note = CommunityService.friendly(error);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _find() => _run(() async {
    _look = await widget.service.look(_code.text);
    if (_look == null) {
      _note = 'Ce code ne correspond à aucune communauté.';
    } else if (_look!.waiting) {
      _note = 'Ta demande attend la réponse d’un responsable.';
    }
  });

  Future<void> _join() => _run(() async {
    final answer = await widget.service.join(_code.text);
    if (answer == 'joined' && mounted) {
      return Navigator.pop(context, _look!.community.id);
    }
    _note = switch (answer) {
      'waiting' => 'Demande envoyée. Un responsable va répondre.',
      'refused' => 'Ta demande a été refusée. Réessaie dans une semaine.',
      'forbidden' => 'Un élève entre seulement dans une communauté de son école, et ne la dirige pas.',
      _ => 'Ce code ne correspond à aucune communauté.',
    };
  });

  @override
  Widget build(BuildContext context) {
    final look = _look;
    return Scaffold(
      appBar: AppBar(
        title: GlowTitle(
          widget.code == null ? 'Entrer avec un code' : 'Communauté',
          size: 22,
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              if (widget.code == null)
                TextField(
                  controller: _code,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => setState(() {
                    _look = null;
                    _note = null;
                  }),
                  onSubmitted: (_) => _find(),
                  decoration: InputDecoration(
                    labelText: tr('Code de la communauté'),
                    hintText: 'ABCDE-FGHJK',
                    prefixIcon: const Icon(Icons.vpn_key_rounded),
                  ),
                ),
              const SizedBox(height: 14),
              if (look == null)
                FilledButton(
                  onPressed: _busy || _code.text.trim().length < 10
                      ? null
                      : _find,
                  child: const Text('Voir la communauté'),
                )
              else ...[
                GlowCard(
                  color: communityColor(look.community.color),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CommunityBadge(look.community, size: 58),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text.user(
                                  look.community.name,
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text('${look.community.members} membres'),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (look.community.about.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text.user(look.community.about),
                      ],
                      if (look.community.rules.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        const Text(
                          'Règles de la communauté',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text.user(look.community.rules),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (look.joined)
                  FilledButton(
                    onPressed: () => Navigator.pop(context, look.community.id),
                    child: const Text('Ouvrir'),
                  )
                else if (!look.allowed)
                  const Text(
                    'Un élève entre seulement dans une communauté de son école, et ne la dirige pas.',
                  )
                else if (!look.waiting && _note == null)
                  FilledButton(
                    onPressed: _busy ? null : _join,
                    child: Text(
                      look.community.approval ? 'Demander à entrer' : 'Entrer',
                    ),
                  ),
              ],
              if (_note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(_note!, textAlign: TextAlign.center),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Créer ou modifier.
class CommunityEditPage extends StatefulWidget {
  const CommunityEditPage({
    super.key,
    this.community,
    this.service = const CommunityService(),
  });
  final Community? community;
  final CommunityService service;

  @override
  State<CommunityEditPage> createState() => _CommunityEditPageState();
}

class _CommunityEditPageState extends State<CommunityEditPage> {
  late final _name = TextEditingController(text: widget.community?.name);
  late final _about = TextEditingController(text: widget.community?.about);
  late final _rules = TextEditingController(text: widget.community?.rules);
  late String _emoji = widget.community?.emoji ?? '🕊️';
  late int _color = widget.community?.color ?? 0;
  late bool _approval = widget.community?.approval ?? true;

  /// Une nouvelle communauté se montre, sauf si l'on dit non ici.
  /// Null tant qu'on ne sait pas : on ne change alors rien.
  bool? _findable = true;
  Map<String, String> _schools = const {};
  String? _school;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.community case final community?) {
      _findable = null;
      unawaited(_loadFindable(community.id));
    } else {
      unawaited(_loadSchools());
    }
  }

  Future<void> _loadFindable(String id) async {
    try {
      final found = await widget.service.findable(id);
      if (mounted) setState(() => _findable = found);
    } catch (_) {
      // Le réglage reste comme il est.
    }
  }

  Future<void> _loadSchools() async {
    try {
      final found = await widget.service.mySchools();
      if (mounted) setState(() => _schools = found);
    } catch (_) {
      // Sans école, la communauté est pour tout le monde.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    _rules.dispose();
    super.dispose();
  }

  Community get _draft => Community(
    id: widget.community?.id ?? '',
    name: _name.text.trim(),
    about: _about.text.trim(),
    rules: _rules.text.trim(),
    emoji: _emoji,
    color: _color,
    approval: _approval,
  );

  Future<void> _save() async {
    if (_name.text.trim().length < 2) {
      return showMsg(
        context,
        'Choisissez un nom de 2 à 60 caractères.',
        isError: true,
      );
    }
    setState(() => _busy = true);
    String? id = widget.community?.id;
    final done = await _attempt(context, () async {
      if (id == null) {
        id = await widget.service.create(_draft, school: _school);
      } else {
        await widget.service.update(_draft);
      }
      if (_findable case final on?) {
        await widget.service.setFindable(id!, on);
      }
    });
    if (!mounted) return;
    done ? Navigator.pop(context, id) : setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final fresh = widget.community == null;
    return Scaffold(
      appBar: AppBar(
        title: GlowTitle(fresh ? 'Nouvelle communauté' : 'Modifier', size: 22),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
            children: [
              Center(
                child: Semantics(
                  button: true,
                  label: tr('Changer l’emblème'),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(30),
                    onTap: () async {
                      final emoji = await pickEmoji(context);
                      if (emoji != null && mounted) {
                        setState(() => _emoji = emoji);
                      }
                    },
                    child: CommunityBadge(_draft, size: 92),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                children: [
                  for (final (i, color) in Nuit.cycle.indexed)
                    Semantics(
                      button: true,
                      selected: i == _color,
                      label: '${tr('Couleur')} ${i + 1}',
                      child: InkResponse(
                        radius: 24,
                        onTap: () => setState(() => _color = i),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: color,
                            border: i == _color
                                ? Border.all(color: Nuit.fort, width: 3)
                                : null,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _name,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: tr('Nom de la communauté'),
                ),
              ),
              TextField(
                controller: _about,
                maxLength: 500,
                minLines: 2,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: tr('À quoi sert-elle ?'),
                ),
              ),
              if (!fresh) ...[
                TextField(
                  controller: _rules,
                  maxLength: 1000,
                  minLines: 2,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: tr('Règles de la communauté'),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _approval,
                  onChanged: (value) => setState(() => _approval = value),
                  title: const Text('Accepter chaque personne'),
                  subtitle: const Text(
                    'Sinon, toute personne qui a le code entre tout de suite.',
                  ),
                ),
              ],
              if (fresh && _schools.isNotEmpty) ...[
                DropdownButtonFormField<String?>(
                  initialValue: _school,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('Pour qui ?')),
                  items: [
                    const DropdownMenuItem(child: Text('Pour les adultes')),
                    for (final school in _schools.entries)
                      DropdownMenuItem(
                        value: school.key,
                        child: Text.user('🏫 ${school.value}'),
                      ),
                  ],
                  onChanged: (value) => setState(() => _school = value),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Les élèves entrent seulement dans une communauté de leur école.',
                    style: TextStyle(color: Nuit.soft, fontSize: 13.5),
                  ),
                ),
              ],
              if (_findable case final on?)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: on,
                  onChanged: (value) => setState(() => _findable = value),
                  title: const Text('Visible dans la recherche'),
                  subtitle: const Text(
                    'On voit son nom et le nombre de membres, jamais les messages.',
                  ),
                ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(fresh ? 'Créer' : 'Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Les personnes et les demandes. Réservé aux responsables.
class CommunityPeoplePage extends StatefulWidget {
  const CommunityPeoplePage({
    super.key,
    required this.community,
    this.service = const CommunityService(),
  });
  final Community community;
  final CommunityService service;

  @override
  State<CommunityPeoplePage> createState() => _CommunityPeoplePageState();
}

class _CommunityPeoplePageState extends State<CommunityPeoplePage> {
  ({List<Map<String, dynamic>> members, List<Map<String, dynamic>> asks})?
  _people;
  bool _failed = false;
  String _search = '';

  String get _id => widget.community.id;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final found = await widget.service.people(_id);
      if (mounted) setState(() => _people = found);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _do(Future<void> Function() action, [String? done]) async {
    if (await _attempt(context, action, done)) await _load();
  }

  Future<void> _add() async {
    final present = {for (final p in _people!.members) p['id'].toString()};
    final chosen = await Navigator.push<List<Map<String, dynamic>>>(
      context,
      MaterialPageRoute(
        builder: (_) => PeoplePickerPage(
          title: 'Ajouter des personnes',
          multiple: true,
          action: 'Ajouter',
          empty: 'Tous vos contacts sont déjà ici.',
          load: () async => (await ContactService.known())
              .where((p) => !present.contains(p['id'].toString()))
              .toList(),
        ),
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    try {
      final n = await widget.service.add(_id, [
        for (final p in chosen) p['id'].toString(),
      ]);
      if (!mounted) return;
      showMsg(
        context,
        n == chosen.length
            ? 'Personnes ajoutées.'
            : '$n personnes ajoutées. Un élève entre seulement dans une communauté de son école.',
      );
      await _load();
    } catch (error) {
      if (mounted) {
        showMsg(context, CommunityService.friendly(error), isError: true);
      }
    }
  }

  Widget _face(Map<String, dynamic> p) => ColombeAvatar(
    name: p['name'].toString(),
    photoUrl: p['avatar_url']?.toString(),
    design: p['avatar_design'] as int?,
    radius: 21,
    opens: true,
  );

  @override
  Widget build(BuildContext context) {
    final people = _people, owner = widget.community.owner;
    return Scaffold(
      appBar: AppBar(
        title: const GlowTitle('Personnes', size: 24),
        actions: [
          IconButton(
            tooltip: tr('Ajouter des personnes'),
            onPressed: people == null ? null : _add,
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ],
      ),
      body: people == null
          ? Center(
              child: _failed
                  ? TextButton(onPressed: _load, child: const Text('Réessayer'))
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 30),
              children: [
                if (people.asks.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: GlowTitle('Demandes', size: 18),
                  ),
                for (final p in people.asks)
                  ListTile(
                    leading: _face(p),
                    title: Text.user(p['name'].toString()),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: tr('Refuser'),
                          onPressed: () => _do(
                            () => widget.service.answer(
                              _id,
                              p['id'].toString(),
                              false,
                            ),
                          ),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Nuit.alerte,
                          ),
                        ),
                        IconButton.filled(
                          tooltip: tr('Accepter'),
                          onPressed: () => _do(
                            () => widget.service.answer(
                              _id,
                              p['id'].toString(),
                              true,
                            ),
                          ),
                          icon: const Icon(Icons.check_rounded),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: TextField(
                    onChanged: (value) =>
                        setState(() => _search = value.trim().toLowerCase()),
                    decoration: InputDecoration(
                      hintText: tr('Rechercher'),
                      prefixIcon: const Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                for (final p in people.members)
                  if (p['name'].toString().toLowerCase().contains(_search))
                    ListTile(
                      leading: _face(p),
                      title: Text.user(p['name'].toString()),
                      subtitle: switch (p['role']) {
                        'owner' => const Text('Propriétaire'),
                        'admin' => const Text('Responsable'),
                        _ => null,
                      },
                      trailing:
                          p['role'] == 'owner' ||
                              (p['role'] == 'admin' && !owner)
                          ? null
                          : PopupMenuButton<String>(
                              onSelected: (role) async {
                                if (role == 'owner' &&
                                    !await _sure(
                                      context,
                                      'Donner la communauté ?',
                                      'Cette personne devient propriétaire. Tu restes responsable.',
                                      'Donner',
                                    )) {
                                  return;
                                }
                                await _do(
                                  () => widget.service.setRole(
                                    _id,
                                    p['id'].toString(),
                                    role,
                                  ),
                                );
                                if (role == 'owner' && context.mounted) {
                                  Navigator.pop(context);
                                }
                              },
                              itemBuilder: (_) => [
                                if (owner)
                                  PopupMenuItem(
                                    value: p['role'] == 'admin'
                                        ? 'member'
                                        : 'admin',
                                    child: Text(
                                      p['role'] == 'admin'
                                          ? 'Retirer le rôle de responsable'
                                          : 'Nommer responsable',
                                    ),
                                  ),
                                if (owner && p['role'] == 'admin')
                                  const PopupMenuItem(
                                    value: 'owner',
                                    child: Text('Donner la communauté'),
                                  ),
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Retirer de la communauté'),
                                ),
                              ],
                            ),
                    ),
              ],
            ),
    );
  }
}

/// Un événement : tout le monde est prévenu et peut répondre.
class CommunityEventPage extends StatefulWidget {
  const CommunityEventPage({
    super.key,
    required this.community,
    this.service = const CommunityService(),
    this.now = DateTime.now,
  });
  final Community community;
  final CommunityService service;
  final DateTime Function() now;

  @override
  State<CommunityEventPage> createState() => _CommunityEventPageState();
}

class _CommunityEventPageState extends State<CommunityEventPage> {
  final _title = TextEditingController();
  final _place = TextEditingController();
  final _details = TextEditingController();
  late DateTime _at = () {
    final now = widget.now();
    return DateTime(now.year, now.month, now.day + 1, 15);
  }();
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _day() async {
    final now = widget.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day - 1),
    );
    if (day != null && mounted) {
      setState(
        () =>
            _at = DateTime(day.year, day.month, day.day, _at.hour, _at.minute),
      );
    }
  }

  Future<void> _hour() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time != null && mounted) {
      setState(
        () => _at = DateTime(
          _at.year,
          _at.month,
          _at.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> _save() async {
    if (_title.text.trim().length < 2) {
      return showMsg(context, 'Écris un titre.', isError: true);
    }
    setState(() => _busy = true);
    final done = await _attempt(
      context,
      () => widget.service.addEvent(
        widget.community.id,
        title: _title.text,
        place: _place.text,
        details: _details.text,
        at: _at,
      ),
      'Événement publié. Tout le monde est prévenu.',
    );
    if (!mounted) return;
    done ? Navigator.pop(context) : setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Nouvel événement', size: 22)),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
          children: [
            TextField(
              controller: _title,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: tr('Titre')),
            ),
            GlowRow(
              icon: Icons.event_rounded,
              color: Nuit.vert,
              title: 'Date',
              onTap: _day,
              trailing: Text.user(
                MaterialLocalizations.of(context).formatMediumDate(_at),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            GlowRow(
              icon: Icons.schedule_rounded,
              color: Nuit.bleu,
              title: 'Heure',
              onTap: _hour,
              trailing: Text.user(
                '${_at.hour.toString().padLeft(2, '0')}:${_at.minute.toString().padLeft(2, '0')}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _place,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: tr('Lieu')),
            ),
            TextField(
              controller: _details,
              maxLength: 500,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: tr('Détails')),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Publier'),
            ),
          ],
        ),
      ),
    ),
  );
}

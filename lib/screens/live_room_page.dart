import 'dart:async';

import '../ui.dart';

import '../services/campus.dart';
import '../services/live.dart';
import '../services/live_captions.dart';
import '../services/live_class.dart';
import '../services/screen_share.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_spaces.dart';

/// La salle du cours en direct.
class LiveRoomPage extends StatefulWidget {
  const LiveRoomPage({
    super.key,
    required this.campus,
    required this.session,
    required this.title,
    required this.room,
  });
  final Campus campus;
  final String session, title;
  final LiveClass room;

  @override
  State<LiveRoomPage> createState() => _LiveRoomPageState();
}

class _LiveRoomPageState extends State<LiveRoomPage> {
  bool _host = false, _hand = false, _busy = false, _over = false;
  int _here = 0, _group = 0, _groups = 0;

  /// Devant la porte : `waiting` ou `soon`.
  String? _door;
  bool _guard = false, _moving = false;
  String _spoken = 'fr';
  late final _captions = LiveCaptions(widget.campus, widget.session);
  late final _speech = TeacherSpeech(
    (words) => widget.campus.caption(widget.session, words, _spoken),
  );
  String? _problem;
  final _people = ValueNotifier<List<Line>>([]);
  Timer? _beats, _looks;

  LiveClass get _room => widget.room;

  @override
  void initState() {
    super.initState();
    _room.addListener(_changed);
    _captions.addListener(_changed);
    // Les groupes changent : la base prévient, sans attendre le tour suivant.
    Live.school.addListener(_beat);
    unawaited(_join());
  }

  @override
  void dispose() {
    _beats?.cancel();
    _looks?.cancel();
    Live.school.removeListener(_beat);
    _room.removeListener(_changed);
    _captions.removeListener(_changed);
    _captions.dispose();
    unawaited(_speech.stop());
    unawaited(_room.leave());
    _people.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (_room.state == LiveState.closed) _finish();
    setState(() {});
  }

  void _finish() {
    _beats?.cancel();
    _looks?.cancel();
    unawaited(_speech.stop());
    _over = true;
  }

  Future<void> _join() async {
    try {
      while (true) {
        final door = await widget.campus.knock(widget.session);
        if (!mounted) return;
        if (door == 'in') break;
        if (door == 'ended' || door == 'out') {
          throw Exception(door == 'out' ? 'live_removed' : 'live_ended');
        }
        setState(() => _door = door);
        await Future<void>.delayed(const Duration(seconds: 5));
        if (!mounted) return;
      }
      setState(() => _door = null);
      final ticket = await widget.campus.live(widget.session, 'join');
      if (!mounted) return;
      _host = ticket['host'] == true;
      _group = (ticket['group'] as num?)?.toInt() ?? 0;
      await _room.join('${ticket['url']}', '${ticket['token']}');
      if (!mounted) return;
      _beats = Timer.periodic(const Duration(seconds: 25), (_) => _beat());
      if (_host) {
        _looks = Timer.periodic(const Duration(seconds: 5), (_) => _look());
        unawaited(_look());
        // Le professeur entre avec le micro ; il ouvre sa caméra lui-même.
        await _room.setMic(true);
      }
      unawaited(_beat());
    } catch (error) {
      if (mounted) setState(() => _problem ??= campusError(error));
    }
  }

  Future<void> _beat() async {
    if (_beats == null || _over) return;
    try {
      final now = await widget.campus.beat(widget.session);
      if (!mounted) return;
      setState(() {
        _here = (now['here'] as num?)?.toInt() ?? 0;
        _groups = (now['groups'] as num?)?.toInt() ?? 0;
        if (now['open'] != true) {
          _finish();
        } else if (!_busy) {
          _hand = now['hand'] == true;
        }
      });
      final group = (now['group'] as num?)?.toInt() ?? 0;
      if (now['open'] == true && group != _group) await _follow();
    } catch (_) {
      // Le réseau revient : la prochaine demande dira où l'on en est.
    }
  }

  /// Le professeur a changé mon groupe : je change de salle.
  Future<void> _follow() async {
    if (_moving || _over) return;
    _moving = true;
    try {
      final ticket = await widget.campus.live(widget.session, 'join');
      if (!mounted) return;
      await _room.move('${ticket['url']}', '${ticket['token']}');
      _group = (ticket['group'] as num?)?.toInt() ?? 0;
      if (mounted) setState(() {});
      if (_host) await _room.setMic(true);
    } catch (error) {
      if (mounted) setState(() => _problem ??= campusError(error));
    } finally {
      _moving = false;
    }
  }

  Future<void> _split() async {
    final data = await schoolForm(context, 'Petits groupes', [
      SchoolField(
        'count',
        'Partager la classe au hasard',
        options: {
          if (_groups > 0) '0': 'Ramener tout le monde',
          for (var i = 2; i <= 8; i++) '$i': '$i groupes',
        },
        initial: _groups > 0 ? '0' : '2',
      ),
    ]);
    if (data == null) return;
    await _do(() async {
      await widget.campus.groups(widget.session, int.parse(data['count']!));
      await _beat();
      await _look();
    });
  }

  Future<void> _visit(int group) => _do(() async {
    await widget.campus.group(widget.session, widget.campus.me, group);
    await _beat();
  });

  Future<void> _captionMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Sous-titres',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              for (final MapEntry(:key, :value) in captionLangs.entries)
                ListTile(
                  leading: Icon(
                    _captions.lang == key
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                  ),
                  title: Text.user(value),
                  onTap: () => Navigator.pop(context, key),
                ),
              ListTile(
                leading: const Icon(Icons.closed_caption_disabled_rounded),
                title: const Text('Sans sous-titres'),
                onTap: () => Navigator.pop(context, 'off'),
              ),
              if (_host) ...[
                const Divider(),
                if (TeacherSpeech.possible)
                  ListTile(
                    leading: Icon(
                      _speech.live.value
                          ? Icons.stop_circle_rounded
                          : Icons.record_voice_over_rounded,
                      color: Nuit.aqua,
                    ),
                    title: Text(
                      _speech.live.value
                          ? 'Ne plus écrire ma voix'
                          : 'Écrire ma voix pour la classe',
                    ),
                    subtitle: const Text(
                      'Le navigateur reconnaît la voix avec son propre service.',
                    ),
                    onTap: () => Navigator.pop(context, 'speech'),
                  )
                else
                  const ListTile(
                    leading: Icon(Icons.computer_rounded),
                    title: Text(
                      'Pour écrire ta voix, donne le cours depuis Chrome sur un ordinateur.',
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.edit_rounded, color: Nuit.aqua),
                  title: const Text('Écrire une phrase'),
                  onTap: () => Navigator.pop(context, 'write'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'speech') {
      if (_speech.live.value) {
        await _speech.stop();
        if (mounted) setState(() {});
        return;
      }
    }
    if (choice == 'speech' || choice == 'write') {
      final data = await schoolForm(
        context,
        choice == 'write' ? 'Écrire une phrase' : 'Écrire ma voix',
        [
          if (choice == 'write')
            const SchoolField('words', 'Phrase pour la classe', lines: 3),
          SchoolField(
            'lang',
            'Je parle en',
            options: {
              for (final l in captionLangs.entries)
                if (choice == 'write' ||
                    TeacherSpeech.locales.containsKey(l.key))
                  l.key: l.value,
            },
            initial: _spoken,
          ),
        ],
      );
      if (data == null) return;
      _spoken = data['lang']!;
      if (choice == 'write') {
        await _do(
          () => widget.campus.caption(widget.session, data['words']!, _spoken),
        );
      } else if (!await _speech.start(_spoken) && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ce navigateur ne reconnaît pas la voix.'),
          ),
        );
      }
      if (mounted && _captions.lang == null) _captions.choose(_spoken);
      if (mounted) setState(() {});
      return;
    }
    _captions.choose(choice == 'off' ? null : choice);
  }

  Widget _captionBox() {
    final lines = _captions.lines;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 120),
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xDD141B2B),
        borderRadius: BorderRadius.circular(14),
      ),
      child: SingleChildScrollView(
        reverse: true,
        child: lines.isEmpty
            ? const Text(
                'Les sous-titres arrivent ici quand le professeur les ouvre.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70),
              )
            : Text.user(
                [
                  for (final l in lines.skip(
                    lines.length > 3 ? lines.length - 3 : 0,
                  ))
                    LiveCaptions.words(l),
                  if (_captions.limited)
                    '(${tr('Traduction arrêtée pour aujourd’hui')})',
                ].join('\n'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 17),
              ),
      ),
    );
  }

  Future<void> _look() async {
    try {
      final people = await widget.campus.livePeople(widget.session);
      if (!mounted) return;
      _people.value = people;
      setState(() => _here = people.where((p) => p['here'] == true).length + 1);
    } catch (_) {
      // Même chose : on réessaie dans cinq secondes.
    }
  }

  Future<void> _do(
    Future<void> Function() action, {
    bool screen = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              screen
                  ? screenProblem(error)
                  : '$error'.contains(RegExp('NotAllowed|ermission'))
                  ? 'Autorise le micro et la caméra dans les réglages de l’appareil.'
                  : campusError(error),
            ),
          ),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _raise() => _do(() async {
    await widget.campus.hand(widget.session, !_hand);
    _hand = !_hand;
  });

  Future<void> _manage(Line person, String act) => _do(() async {
    await widget.campus.live(widget.session, act, '${person['id']}');
    await _look();
  });

  Future<void> _end() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Terminer le direct ?'),
        content: const Text('Toute la classe sort. La présence est gardée.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Continuer le cours'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Terminer'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _do(() async {
      await widget.campus.live(widget.session, 'end');
      if (mounted) Navigator.pop(context);
    });
  }

  void _showPeople() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .7,
      ),
      child: ValueListenableBuilder(
        valueListenable: _people,
        builder: (context, people, _) {
          final here = people.where((p) => p['here'] == true).toList();
          final door = people.where((p) => p['waiting'] == true).toList();
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
            children: [
              SwitchListTile(
                title: const Text('Salle d’attente'),
                subtitle: const Text('Tu fais entrer chaque élève.'),
                value: _guard,
                onChanged: (on) => _do(() async {
                  await widget.campus.waiting(widget.session, on);
                  _guard = on;
                  await _look();
                }),
              ),
              if (door.isNotEmpty) ...[
                ListTile(
                  title: Text(
                    '${door.length} personne(s) à la porte',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  trailing: FilledButton(
                    onPressed: () => _do(() async {
                      await widget.campus.admit(widget.session);
                      await _look();
                    }),
                    child: const Text('Tous'),
                  ),
                ),
                for (final person in door)
                  ListTile(
                    leading: const Icon(
                      Icons.door_front_door_rounded,
                      color: Nuit.attention,
                    ),
                    title: Text.user('${person['name']}'),
                    trailing: TextButton(
                      onPressed: () => _do(() async {
                        await widget.campus.admit(
                          widget.session,
                          '${person['id']}',
                        );
                        await _look();
                      }),
                      child: const Text('Faire entrer'),
                    ),
                  ),
                const Divider(),
              ],
              if (_groups > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i <= _groups; i++)
                        ActionChip(
                          avatar: i == _group
                              ? const Icon(Icons.check_rounded)
                              : null,
                          label: Text(i == 0 ? 'Salle du cours' : 'Groupe $i'),
                          onPressed: i == _group
                              ? null
                              : () {
                                  Navigator.pop(context);
                                  _visit(i);
                                },
                        ),
                    ],
                  ),
                ),
              if (here.isEmpty && door.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    'Personne n’est encore entré. Ta classe a reçu une notification.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final person in here)
                ListTile(
                  leading: Icon(
                    person['talking'] == true
                        ? Icons.mic_rounded
                        : person['hand'] == true
                        ? Icons.back_hand_rounded
                        : Icons.person_rounded,
                    color: person['hand'] == true
                        ? Nuit.attention
                        : person['talking'] == true
                        ? Nuit.bon
                        : Nuit.soft,
                  ),
                  title: Text.user('${person['name']}'),
                  subtitle: person['hand'] == true
                      ? const Text('Demande la parole')
                      : (person['group'] as num? ?? 0) > 0
                      ? Text('Groupe ${person['group']}')
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tr(
                          person['talking'] == true
                              ? 'Reprendre le micro'
                              : 'Donner le micro',
                        ),
                        onPressed: () => _manage(
                          person,
                          person['talking'] == true ? 'mute' : 'talk',
                        ),
                        icon: Icon(
                          person['talking'] == true
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Faire sortir'),
                        onPressed: () => _manage(person, 'remove'),
                        icon: const Icon(Icons.logout_rounded),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );

  Widget _wait(IconData icon, String title, [String? text]) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 54, color: Colors.white70),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (text != null) ...[
            const SizedBox(height: 6),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _stage() {
    if (_problem != null) {
      return _wait(Icons.info_outline_rounded, _problem!);
    }
    if (_door != null) {
      return _wait(
        Icons.door_front_door_rounded,
        _door == 'soon' ? 'Le cours va commencer' : 'Tu es à la porte',
        _door == 'soon'
            ? 'Reste ici : tu entreras quand le professeur commence.'
            : 'Le professeur va te faire entrer.',
      );
    }
    if (_over) {
      return _wait(
        Icons.check_circle_outline_rounded,
        'Le direct est terminé',
        'Ta présence est enregistrée.',
      );
    }
    return switch (_room.state) {
      LiveState.joining => const Center(
        child: CircularProgressIndicator(color: Colors.white),
      ),
      LiveState.lost => _wait(
        Icons.wifi_off_rounded,
        'Le réseau est faible',
        'On te reconnecte…',
      ),
      _ =>
        _room.view() ??
            (_host
                ? _wait(
                    _room.screen
                        ? Icons.screen_share_rounded
                        : Icons.videocam_off_rounded,
                    _room.screen
                        ? 'La classe voit ton écran'
                        : 'La classe t’entend',
                    _room.screen
                        ? null
                        : 'Ouvre ta caméra ou partage ton écran.',
                  )
                : _group > 0
                ? _wait(
                    Icons.groups_rounded,
                    'Groupe $_group',
                    'Ouvre ton micro et travaillez ensemble.',
                  )
                : _wait(
                    Icons.hearing_rounded,
                    'Tu es dans le cours',
                    'Le professeur parle. Sa vidéo arrivera ici.',
                  )),
    };
  }

  @override
  Widget build(BuildContext context) {
    final open = !_over && _problem == null && _room.state == LiveState.open;
    final hands = _people.value
        .where((p) => p['hand'] == true || p['waiting'] == true)
        .length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 14, 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Sortir'),
                    color: Colors.white,
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text.user(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (open) ...[
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Nuit.rouge,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'En direct',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Icon(
                      Icons.people_alt_rounded,
                      size: 18,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 4),
                    Text.user(
                      '$_here',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(child: _stage()),
            if (open && _room.silent)
              Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton.icon(
                  onPressed: () => _do(_room.hear),
                  icon: const Icon(Icons.volume_up_rounded),
                  label: const Text('Activer le son'),
                ),
              ),
            if (open && _captions.lang != null) _captionBox(),
            if (open && !_host)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  _group > 0
                      ? 'Groupe $_group : vous vous entendez entre vous.'
                      : _room.canTalk
                      ? 'Le professeur te donne la parole.'
                      : _hand
                      ? 'Main levée : le professeur te voit.'
                      : 'Ta caméra et ton micro sont fermés.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  if (open && _room.canTalk)
                    RoundAction(
                      size: 54,
                      icon: _room.mic
                          ? Icons.mic_rounded
                          : Icons.mic_off_rounded,
                      color: _room.mic ? Nuit.vert : Nuit.raised,
                      tooltip: _room.mic
                          ? 'Couper mon micro'
                          : 'Ouvrir mon micro',
                      onPressed: () => _do(() => _room.setMic(!_room.mic)),
                    ),
                  if (open && _host) ...[
                    RoundAction(
                      size: 54,
                      icon: _room.camera
                          ? Icons.videocam_rounded
                          : Icons.videocam_off_rounded,
                      color: _room.camera ? Nuit.vert : Nuit.raised,
                      tooltip: _room.camera
                          ? 'Couper ma caméra'
                          : 'Ouvrir ma caméra',
                      onPressed: () =>
                          _do(() => _room.setCamera(!_room.camera)),
                    ),
                    RoundAction(
                      size: 54,
                      icon: _room.screen
                          ? Icons.stop_screen_share_rounded
                          : Icons.screen_share_rounded,
                      color: _room.screen ? Nuit.vert : Nuit.raised,
                      tooltip: _room.screen
                          ? 'Arrêter le partage'
                          : 'Partager mon écran',
                      onPressed: () => _do(
                        () => _room.setScreen(context, !_room.screen),
                        screen: true,
                      ),
                    ),
                    Badge(
                      isLabelVisible: hands > 0,
                      label: Text.user('$hands'),
                      child: RoundAction(
                        size: 54,
                        icon: Icons.groups_rounded,
                        color: Nuit.raised,
                        tooltip: 'La classe',
                        onPressed: _showPeople,
                      ),
                    ),
                  ],
                  if (open && !_host && !_room.canTalk)
                    RoundAction(
                      size: 54,
                      icon: Icons.back_hand_rounded,
                      color: _hand ? Nuit.orange : Nuit.raised,
                      tooltip: _hand ? 'Baisser la main' : 'Lever la main',
                      onPressed: _raise,
                    ),
                  if (open && _host)
                    RoundAction(
                      size: 54,
                      icon: Icons.workspaces_rounded,
                      color: _groups > 0 ? Nuit.vert : Nuit.raised,
                      tooltip: 'Petits groupes',
                      onPressed: _split,
                    ),
                  if (open)
                    RoundAction(
                      size: 54,
                      icon: Icons.closed_caption_rounded,
                      color: _captions.lang != null ? Nuit.vert : Nuit.raised,
                      tooltip: 'Sous-titres',
                      onPressed: _captionMenu,
                    ),
                  if (open && _host)
                    RoundAction(
                      size: 54,
                      icon: Icons.stop_rounded,
                      color: Nuit.rouge,
                      tooltip: 'Terminer le direct',
                      onPressed: _end,
                    )
                  else
                    RoundAction(
                      size: 54,
                      icon: Icons.logout_rounded,
                      color: Nuit.rouge,
                      tooltip: 'Sortir',
                      onPressed: () => Navigator.maybePop(context),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Qui est venu, et combien de temps : écrit par le serveur.
class LivePresencePage extends StatefulWidget {
  const LivePresencePage({
    super.key,
    required this.campus,
    required this.session,
  });
  final Campus campus;
  final String session;

  @override
  State<LivePresencePage> createState() => _LivePresencePageState();
}

class _LivePresencePageState extends State<LivePresencePage> {
  late Future<List<Line>> _people = widget.campus.livePeople(widget.session);

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Présence au direct',
    child: FutureBuilder(
      future: _people,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return GlowRow(
            icon: Icons.cloud_off_rounded,
            color: Nuit.rouge,
            title: 'Chargement impossible',
            subtitle: 'Toucher pour réessayer',
            onTap: () => setState(
              () => _people = widget.campus.livePeople(widget.session),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final people = snapshot.data!;
        final came = people.where((p) => p['came'] == true).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.user(
              '$came / ${people.length} ${tr('présents')}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            for (final person in people)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  person['came'] == true
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
                  color: person['came'] == true ? Nuit.bon : Nuit.soft,
                ),
                title: Text.user('${person['name']}'),
                trailing: person['came'] == true
                    ? Text.user('${person['minutes']} min')
                    : const Text('Absent'),
              ),
          ],
        );
      },
    ),
  );
}

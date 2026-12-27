import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'ai_assistant_page.dart';
import 'call_pages.dart';
import 'group_call_page.dart';
import 'help_page.dart';
import 'home_page.dart';
import 'my_code_page.dart';
import 'notices_page.dart';
import 'profile_page.dart';
import 'school_workspace_page.dart';
import 'status_page.dart';
import '../services/call_history.dart';
import '../services/notice_service.dart';
import '../services/ring_service.dart';
import '../widgets/colombe_brand.dart';
import '../widgets/constellation.dart';
import '../widgets/nuit.dart';
import '../widgets/school_spaces.dart';
import '../widgets/update_prompt.dart';

class FeatureHubPage extends StatefulWidget {
  const FeatureHubPage({super.key, this.initialSection = 0});
  final int initialSection;

  @override
  State<FeatureHubPage> createState() => _FeatureHubPageState();
}

class _FeatureHubPageState extends State<FeatureHubPage> {
  final List<RealtimeChannel> _callInvitations = [];
  final Set<String> _handledCalls = {};
  late final AppLifecycleListener _lifecycle;
  bool _showingCallInvite = false;
  Timer? _updateTimer, _callTimer;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
    _visited.add(_section);
    unawaited(_listenForCallInvitations());
    unawaited(_checkCalls());
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(_checkCalls());
        unawaited(CallHistory.count());
      },
    );
    unawaited(CallHistory.count());
    NoticeService.opened.addListener(_openNotice);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openNotice());
    // Un groupe créé à l'instant n'a pas encore de ligne directe.
    _callTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_checkCalls());
      }
    });
    _updateTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && !_showingCallInvite) unawaited(offerUpdate(context));
    });
  }

  /// Un appel arrivé pendant que l'application était fermée.
  Future<void> _checkCalls() async {
    try {
      for (final call in await RingService.incoming()) {
        if (mounted) _onCallInvitation(call);
      }
    } catch (_) {
      // Hors connexion, aucun appel ne peut être pris.
    }
  }

  void _openNotice() {
    final target = NoticeService.opened.value;
    if (target == null || !mounted) return;
    NoticeService.opened.value = null;
    if (target['page'] == 'call') {
      unawaited(_checkCalls());
      return;
    }
    unawaited(openNotice(context, target).then((_) {}, onError: (Object _) {}));
  }

  Future<void> _listenForCallInvitations() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return;
    try {
      final memberships = await supabase
          .from('conversation_members')
          .select('conversation_id, conversations!inner(kind)')
          .eq('user_id', userId);
      for (final row in memberships) {
        final conversationId = row['conversation_id']?.toString();
        if (conversationId == null) continue;
        final channel = supabase.channel(
          'colombe-invite-$conversationId-$userId',
          opts: const RealtimeChannelConfig(private: true),
        )..onBroadcast(event: 'call-invite', callback: _onCallInvitation);
        _callInvitations.add(channel);
        channel.subscribe();
      }
    } catch (_) {
      // L’utilisateur peut toujours ouvrir les appels; les invitations restent désactivées si Realtime est indisponible.
    }
  }

  Map<String, dynamic> _inviteData(Map<String, dynamic> message) {
    final nested = message['payload'];
    return nested is Map ? Map<String, dynamic>.from(nested) : message;
  }

  void _onCallInvitation(Map<String, dynamic> raw) {
    final invite = _inviteData(raw);
    final callId = invite['call_id']?.toString();
    final conversationId = invite['conversation_id']?.toString();
    final callerId = invite['from_user_id']?.toString();
    final offer = invite['offer'];
    if (callId == null ||
        conversationId == null ||
        callerId == null ||
        callId.isEmpty ||
        callerId == supabase.auth.currentUser?.id ||
        offer is! Map ||
        _handledCalls.contains(callId)) {
      return;
    }
    _handledCalls.add(callId);
    if (_showingCallInvite) return;
    _showingCallInvite = true;
    unawaited(_presentCall(callId, conversationId, callerId, invite));
  }

  Future<void> _presentCall(
    String callId,
    String conversationId,
    String callerId,
    Map<String, dynamic> invite,
  ) async {
    final group = invite['group_call'] == true;
    var title = invite['conversation_title']?.toString() ?? 'Appel COLOMBE';
    if (!group) {
      // En privé, le titre envoyé par l'appelant est le nom de la personne appelée.
      title = 'Appel COLOMBE';
      try {
        final row = await supabase
            .from('profiles')
            .select('display_name')
            .eq('id', callerId)
            .maybeSingle()
            .timeout(const Duration(seconds: 4));
        title = row?['display_name']?.toString() ?? title;
      } catch (_) {
        // On montre quand même l'appel.
      }
    }
    await _showCallInvite(
      callId,
      conversationId,
      callerId,
      title,
      Map<String, dynamic>.from(invite),
      group,
    );
  }

  Future<void> _showCallInvite(
    String callId,
    String conversationId,
    String callerId,
    String title,
    Map<String, dynamic> invite,
    bool groupCall,
  ) async {
    if (!mounted) {
      _showingCallInvite = false;
      return;
    }
    final accept = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: false,
      pageBuilder: (context, _, __) => Scaffold(
        body: ColombeWelcomeBackground(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const ColombeBrand(size: 38),
                      const SizedBox(height: 52),
                      CircleAvatar(
                        radius: 64,
                        backgroundColor: const Color(0xFF21486C),
                        child: Icon(
                          groupCall
                              ? Icons.groups_rounded
                              : Icons.person_rounded,
                          size: 66,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        groupCall
                            ? 'Réunion vidéo entrante'
                            : isAudioOffer(invite['offer'])
                            ? 'Appel audio entrant'
                            : 'Appel vidéo entrant',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 52),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFC93749),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                              ),
                              onPressed: () => Navigator.pop(context, false),
                              icon: const Icon(Icons.call_end_rounded),
                              label: const Text('Refuser'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF00865D),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                              ),
                              onPressed: () => Navigator.pop(context, true),
                              icon: const Icon(Icons.call_rounded),
                              label: const Text('Accepter'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    NoticeService.silence(callId);
    unawaited(
      RingService.done(callId).then((_) async {
        if (accept != true) await CallHistory.refused(callId);
        await CallHistory.load();
      }),
    );
    if (accept == true && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => groupCall
              ? GroupCallSessionPage(
                  conversationId: conversationId,
                  conversationTitle: title,
                  callId: callId,
                  outgoing: false,
                  incomingInvite: invite,
                )
              : CallSessionPage(
                  conversationId: conversationId,
                  conversationTitle: title,
                  callId: callId,
                  outgoing: false,
                  incomingOffer: Map<String, dynamic>.from(
                    invite['offer'] as Map,
                  ),
                ),
        ),
      );
    } else {
      await _declineCall(callId, conversationId, callerId, groupCall);
    }
    _showingCallInvite = false;
  }

  Future<void> _declineCall(
    String callId,
    String conversationId,
    String hostUserId,
    bool groupCall,
  ) async {
    if (groupCall) {
      try {
        await supabase.rpc(
          'leave_group_call',
          params: {'p_conversation_id': conversationId, 'p_call_id': callId},
        );
      } catch (_) {
        // The host may have ended or the invitation may have expired.
      }
      return;
    }
    final topic = 'colombe-call-$conversationId-$callId';
    final channel = supabase.channel(
      topic,
      opts: const RealtimeChannelConfig(private: true),
    );
    final subscribed = Completer<void>();
    channel.subscribe((status, error) {
      if (status == RealtimeSubscribeStatus.subscribed &&
          !subscribed.isCompleted) {
        subscribed.complete();
      } else if (error != null && !subscribed.isCompleted) {
        subscribed.completeError(error);
      }
    });
    try {
      await subscribed.future.timeout(const Duration(seconds: 8));
      await channel.sendBroadcastMessage(
        event: 'signal',
        payload: {
          'type': 'decline',
          'call_id': callId,
          'from_user_id': supabase.auth.currentUser?.id,
          'to_user_id': hostUserId,
        },
      );
    } catch (_) {
      // L'appelant expirera son invitation si l'envoi est impossible.
    } finally {
      await supabase.removeChannel(channel);
    }
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    _callTimer?.cancel();
    _lifecycle.dispose();
    NoticeService.opened.removeListener(_openNotice);
    for (final channel in _callInvitations) {
      unawaited(supabase.removeChannel(channel));
    }
    super.dispose();
  }

  int _section = 0;
  final Set<int> _visited = {0};

  int _shortcut = 0;

  void _selectSection(int index) {
    setState(() {
      // On relit l'école : elle a pu être rejointe entre-temps.
      if (index >= 4 && index <= 6) _shortcut++;
      _section = index;
      if (index == 9) unawaited(CallHistory.load());
      _visited.add(index);
    });
  }

  /// La colombe du milieu : cinq raccourcis, chacun avec son retour.
  Future<void> _openConstellation() async {
    final star = await showConstellation(context);
    if (star == null || !mounted) return;
    void school() {
      Navigator.of(context).pop();
      _selectSection(2);
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => switch (star) {
          ConstellationStar.help => const HelpPage(),
          ConstellationStar.assistant => const AiAssistantPage(),
          ConstellationStar.code => const MyCodePage(),
          ConstellationStar.report => SchoolShortcut(
            view: SchoolView.report,
            onSchool: school,
          ),
          ConstellationStar.homework => SchoolShortcut(
            view: SchoolView.homework,
            onSchool: school,
          ),
        },
      ),
    );
  }

  void _openDashboard() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SchoolShortcut(
          view: SchoolView.dashboard,
          onSchool: () {
            Navigator.of(context).pop();
            _selectSection(2);
          },
        ),
      ),
    );
  }

  /// Ordre de la barre du téléphone. Les statuts sont en haut des messages.
  static const _dock = [0, 9, 2, 3];
  static const List<NuitDestination> _destinations = [
    (icon: Icons.chat_bubble_rounded, color: Nuit.vert, label: 'Messages'),
    (icon: Icons.track_changes_rounded, color: Nuit.violet, label: 'Statuts'),
    (icon: Icons.school_rounded, color: Nuit.orange, label: 'École'),
    (icon: Icons.person_rounded, color: Nuit.rose, label: 'Profil'),
    (icon: Icons.videocam_rounded, color: Nuit.rose, label: 'Cours'),
    (icon: Icons.assignment_rounded, color: Nuit.orange, label: 'Devoirs'),
    (icon: Icons.bar_chart_rounded, color: Nuit.vert, label: 'Tableau'),
    (icon: Icons.smart_toy_rounded, color: Nuit.violet, label: 'Assistant'),
    (icon: Icons.help_rounded, color: Nuit.bleu, label: 'Aide'),
    (icon: Icons.call_rounded, color: Nuit.vert, label: 'Appels'),
  ];

  /// Sur ordinateur, le profil est en bas, comme dans la simulation.
  static const _railOrder = [0, 9, 1, 2, 4, 5, 6, 7, 8, 3];

  Widget _sectionPage(int index) {
    if (!_visited.contains(index)) return const SizedBox.shrink();
    void school() => _selectSection(2);
    return switch (index) {
      0 => HomePage(
        section: HomeSection.messages,
        onSchool: school,
        onDashboard: _openDashboard,
      ),
      1 => const StatusPage(),
      2 => const SchoolWorkspacePage(),
      3 => const ProfilePage(),
      4 => SchoolShortcut(
        key: ValueKey('courses $_shortcut'),
        view: SchoolView.courses,
        onSchool: school,
      ),
      5 => SchoolShortcut(
        key: ValueKey('homework $_shortcut'),
        view: SchoolView.homework,
        onSchool: school,
      ),
      6 => SchoolShortcut(
        key: ValueKey('dashboard $_shortcut'),
        view: SchoolView.dashboard,
        onSchool: school,
      ),
      7 => const AiAssistantPage(),
      8 => const HelpPage(),
      _ => const CallLauncherPage(),
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final section = wide || _dock.contains(_section) ? _section : 0;
      return Scaffold(
        body: Row(
          children: [
            if (wide)
              NuitRail(
                items: [for (final i in _railOrder) _destinations[i]],
                selected: _railOrder.indexOf(section),
                onSelected: (i) => _selectSection(_railOrder[i]),
                counts: {0: CallHistory.unreadMessages, 1: CallHistory.missed},
              ),
            Expanded(
              child: IndexedStack(
                index: section,
                children: [
                  for (var i = 0; i < _destinations.length; i++)
                    _sectionPage(i),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : NuitDock(
                items: [for (final i in _dock) _destinations[i]],
                selected: _dock.indexOf(section),
                onSelected: (i) => _selectSection(_dock[i]),
                onDove: _openConstellation,
                counts: {0: CallHistory.unreadMessages, 1: CallHistory.missed},
              ),
      );
    },
  );
}

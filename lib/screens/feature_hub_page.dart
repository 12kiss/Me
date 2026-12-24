import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'ai_assistant_page.dart';
import 'call_pages.dart';
import 'content_pages.dart';
import 'group_call_page.dart';
import 'home_page.dart';
import 'notices_page.dart';
import 'profile_page.dart';
import 'school_workspace_page.dart';
import '../services/language_service.dart';
import '../services/notice_service.dart';
import '../services/ring_service.dart';
import '../services/theme_service.dart';
import '../widgets/colombe_brand.dart';

class _ProductModule {
  final String title;
  final String description;
  final IconData icon;
  final bool available;

  const _ProductModule({
    required this.title,
    required this.description,
    required this.icon,
    this.available = false,
  });
}

const _modules = <_ProductModule>[
  _ProductModule(
    title: 'Établissements',
    description: 'Adhésions, classes et espace pédagogique',
    icon: Icons.school_outlined,
    available: true,
  ),
  _ProductModule(
    title: 'Messages & groupes',
    description: 'Conversations privées et groupe COLOMBE',
    icon: Icons.forum_outlined,
    available: true,
  ),
  _ProductModule(
    title: 'Appels & réunions',
    description: 'Appels audio, vidéo et réunions',
    icon: Icons.video_call_outlined,
    available: true,
  ),
  _ProductModule(
    title: 'Partage d’écran',
    description: 'Présenter et collaborer en direct',
    icon: Icons.screen_share_outlined,
    available: true,
  ),
  _ProductModule(
    title: 'Cours & PDF',
    description: 'Bibliothèque de cours et exercices',
    icon: Icons.menu_book_outlined,
    available: true,
  ),
  _ProductModule(
    title: 'Agenda scolaire',
    description: 'Organiser les études et les activités',
    icon: Icons.calendar_month_outlined,
    available: true,
  ),
  _ProductModule(
    title: 'COLOMBE IA',
    description: 'Un assistant pour apprendre et travailler',
    icon: Icons.smart_toy_outlined,
    available: true,
  ),
  _ProductModule(
    title: 'Fichiers',
    description: 'Envoyer, recevoir et retrouver des documents',
    icon: Icons.folder_open_outlined,
    available: true,
  ),
  _ProductModule(
    title: 'Mode hors connexion',
    description: 'Consulter les contenus sans Internet',
    icon: Icons.cloud_download_outlined,
    available: true,
  ),
];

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
  bool _canManageLearning = false;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
    _visited.add(_section);
    unawaited(_listenForCallInvitations());
    unawaited(_loadLearningRole());
    unawaited(_checkCalls());
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_checkCalls()));
    NoticeService.opened.addListener(_openNotice);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openNotice());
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

  Future<void> _loadLearningRole() async {
    try {
      final userId = supabase.auth.currentUser?.id;
      if (userId == null) return;
      final profile = await supabase
          .from('profiles')
          .select('app_role')
          .eq('id', userId)
          .single();
      if (mounted) {
        setState(
          () => _canManageLearning =
              profile['app_role'] == 'admin' ||
              profile['app_role'] == 'teacher',
        );
      }
    } catch (_) {
      // Keep the management entry hidden unless the backend confirms the role.
    }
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
                              icon: const Icon(Icons.videocam_rounded),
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
    unawaited(RingService.done(callId));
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
    _lifecycle.dispose();
    NoticeService.opened.removeListener(_openNotice);
    for (final channel in _callInvitations) {
      unawaited(supabase.removeChannel(channel));
    }
    super.dispose();
  }

  Future<void> _openModule(BuildContext context, _ProductModule module) async {
    if (module.available) {
      final Widget page = switch (module.title) {
        'Établissements' => const SchoolWorkspacePage(),
        'Appels & réunions' => const CallLauncherPage(),
        'Partage d’écran' => const CallLauncherPage(startWithScreenShare: true),
        'COLOMBE IA' => const AiAssistantPage(),
        'Cours & PDF' => const LearningResourcesPage(),
        'Agenda scolaire' => const SchoolAgendaPage(),
        'Fichiers' => const ConversationFilesPage(),
        'Mode hors connexion' => const OfflineContentPage(),
        _ => const HomePage(),
      };
      await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _ModuleRoadmapPage(module: module)),
    );
  }

  int _section = 0;
  final Set<int> _visited = {0};

  void _selectSection(int index) {
    setState(() {
      _section = index;
      _visited.add(index);
    });
  }

  static const _destinations = [
    (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, 'Messages'),
    (Icons.groups_outlined, Icons.groups_rounded, 'Groupes'),
    (Icons.school_outlined, Icons.school_rounded, 'École'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'Profil'),
    (Icons.apps_rounded, Icons.apps_rounded, 'Outils'),
  ];

  Widget _sectionPage(int index) {
    if (!_visited.contains(index)) return const SizedBox.shrink();
    return switch (index) {
      0 => const HomePage(section: HomeSection.messages),
      1 => const HomePage(section: HomeSection.groups),
      2 => const SchoolWorkspacePage(),
      3 => const ProfilePage(),
      _ => _buildTools(context),
    };
  }

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF101D32);
    const aqua = Color(0xFF48DAE0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pages = IndexedStack(
          index: _section,
          children: [
            for (var i = 0; i < _destinations.length; i++) _sectionPage(i),
          ],
        );
        return Scaffold(
          body: Row(
            children: [
              if (wide)
                NavigationRail(
                  backgroundColor: navy,
                  extended: true,
                  minExtendedWidth: 210,
                  indicatorColor: aqua,
                  selectedIndex: _section,
                  onDestinationSelected: _selectSection,
                  leading: const Padding(
                    padding: EdgeInsets.fromLTRB(12, 22, 12, 30),
                    child: ColombeBrand(size: 38),
                  ),
                  selectedIconTheme: const IconThemeData(color: navy),
                  unselectedIconTheme: const IconThemeData(
                    color: Colors.white70,
                  ),
                  selectedLabelTextStyle: const TextStyle(
                    color: aqua,
                    fontWeight: FontWeight.bold,
                  ),
                  unselectedLabelTextStyle: const TextStyle(
                    color: Colors.white70,
                  ),
                  destinations: [
                    for (final d in _destinations)
                      NavigationRailDestination(
                        icon: Icon(d.$1),
                        selectedIcon: Icon(d.$2),
                        label: Text(d.$3),
                      ),
                  ],
                ),
              Expanded(child: pages),
            ],
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBarTheme(
                  data: NavigationBarThemeData(
                    backgroundColor: navy,
                    indicatorColor: aqua,
                    labelTextStyle: WidgetStateProperty.resolveWith(
                      (states) => TextStyle(
                        color: states.contains(WidgetState.selected)
                            ? aqua
                            : Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    iconTheme: WidgetStateProperty.resolveWith(
                      (states) => IconThemeData(
                        color: states.contains(WidgetState.selected)
                            ? navy
                            : Colors.white70,
                      ),
                    ),
                  ),
                  child: NavigationBar(
                    height: 68,
                    selectedIndex: _section,
                    onDestinationSelected: _selectSection,
                    destinations: [
                      for (final d in _destinations)
                        NavigationDestination(
                          icon: Icon(d.$1),
                          selectedIcon: Icon(d.$2),
                          label: d.$3,
                        ),
                    ],
                  ),
                ),
        );
      },
    );
  }

  Widget _buildTools(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('COLOMBE'),
        actions: [
          const NoticeBell(),
          if (_canManageLearning)
            IconButton(
              tooltip: 'Gestion pédagogique',
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LearningAdminPage()),
              ),
            ),
          IconButton(
            tooltip: 'Mon profil',
            icon: const Icon(Icons.person_outline),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProfilePage()),
            ),
          ),
          IconButton(
            tooltip: 'Déconnexion',
            icon: const Icon(Icons.logout),
            onPressed: () => supabase.auth.signOut(),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 900
              ? 4
              : constraints.maxWidth >= 600
              ? 3
              : 2;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors:
                        Theme.of(context).extension<ColombePalette>()?.header ??
                        ColombeTheme.midnight.theme
                            .extension<ColombePalette>()!
                            .header,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.secondary,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Bienvenue dans COLOMBE',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Communiquer · Apprendre · Collaborer',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                translate(context, 'Vos outils'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _modules.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 194,
                ),
                itemBuilder: (context, index) {
                  final module = _modules[index];
                  return _ModuleCard(
                    module: module,
                    onTap: () => _openModule(context, module),
                  );
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'Appels individuels et réunions de groupe (4 personnes maximum) sont intégrés. TURN reste à configurer pour certains réseaux. L’assistant IA nécessite sa clé fournisseur côté serveur.',
                style: TextStyle(color: Colors.black54, fontSize: 12),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  final _ProductModule module;
  final VoidCallback onTap;

  const _ModuleCard({required this.module, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const palette = [
      Color(0xFF315CE7),
      Color(0xFF5264D9),
      Color(0xFF078C82),
      Color(0xFF7754D8),
      Color(0xFFD46C28),
      Color(0xFF386BC9),
      Color(0xFFA46B24),
      Color(0xFF168C9D),
      Color(0xFF8058CA),
    ];
    final index = _modules.indexOf(module);
    final color = module.available && index >= 0
        ? Color.lerp(
            Theme.of(context).colorScheme.primary,
            palette[index],
            0.35,
          )!
        : Colors.blueGrey;
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      color,
                      Color.lerp(color, const Color(0xFF102657), 0.5)!,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(module.icon, color: Colors.white, size: 28),
                    const Spacer(),
                    const Icon(
                      Icons.arrow_outward,
                      color: Colors.white70,
                      size: 17,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                translate(context, module.title),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 5),
              Text(
                translate(context, module.description),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 9),
              Text(
                translate(
                  context,
                  module.available ? 'DISPONIBLE' : 'À CONSTRUIRE',
                ),
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleRoadmapPage extends StatelessWidget {
  final _ProductModule module;

  const _ModuleRoadmapPage({required this.module});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(module.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(module.icon, size: 56, color: const Color(0xFF087F70)),
                const SizedBox(height: 16),
                Text(
                  module.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(module.description, textAlign: TextAlign.center),
                const SizedBox(height: 20),
                const Text(
                  'Ce module fait partie du plan COLOMBE, mais n’est pas encore connecté à un service opérationnel. Il sera activé après la mise en place de son stockage, de ses règles d’accès et de son parcours utilisateur.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

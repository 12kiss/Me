import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ui.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_update_service.dart';
import '../services/update_download.dart';
import 'nuit.dart';

/// À l'ouverture, cherche une version plus récente et la propose.
/// Le téléchargement attend un accord : il peut coûter cher en données mobiles.
/// Sur un réseau gratuit, tout se fait seul. [silent] : ne rien proposer à l'écran.
Future<void> offerUpdate(BuildContext context, {bool silent = false}) async {
  if (kIsWeb || !(Platform.isAndroid || Platform.isWindows)) return;
  final download = UpdateDownload.instance;
  if (download.busy) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final last = DateTime.fromMillisecondsSinceEpoch(
      prefs.getInt('colombe_update_check') ?? 0,
    );
    // Une mise à jour commencée se retrouve tout de suite.
    final begun = prefs.getBool(UpdateDownload.pendingKey) ?? false;
    if (!begun && DateTime.now().difference(last) < const Duration(hours: 3)) {
      return;
    }
    final info = await AppUpdateService.checkForUpdates();
    await prefs.setInt(
      'colombe_update_check',
      DateTime.now().millisecondsSinceEpoch,
    );
    if (!info.isUpdateAvailable) {
      await prefs.remove(UpdateDownload.pendingKey);
      return;
    }
    await download.prepare(info);
    if (await AutoUpdate.wanted()) {
      await AutoUpdate.run(download, info);
      return;
    }
    if (!silent && context.mounted) await showUpdate(context, info);
  } catch (_) {
    // Sans réseau, on cherchera à la prochaine ouverture.
  }
}

/// La mise à jour qui se fait seule, sur Android.
class AutoUpdate {
  static const _channel = MethodChannel('colombe/miseajour');
  static const wifiKey = 'colombe_update_auto';
  static const mobileKey = 'colombe_update_mobile';

  /// Ce que la personne a choisi, et le réseau du moment.
  static Future<bool> wanted() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(wifiKey) ?? true)) return false;
    if (prefs.getBool(mobileKey) ?? false) return true;
    try {
      return await _channel.invokeMethod<bool>('free') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Télécharge sans rien montrer. L'installation attend que la personne quitte
  /// COLOMBE ; si Android l'interdit, la ligne « Installer » apparaît.
  static Future<void> run(UpdateDownload download, AppUpdateInfo info) async {
    download.quiet = true;
    await download.start(info);
    final path = download.file?.path;
    var alone = false;
    if (download.step == UpdateStep.ready && path != null) {
      try {
        alone =
            await _channel.invokeMethod<bool>('later', {'path': path}) ?? false;
      } catch (_) {
        // Ancienne application : la ligne « Installer » suffit.
      }
    }
    if (!alone) download.show();
  }
}

/// Les deux réglages de la mise à jour automatique.
class AutoUpdateChoice extends StatefulWidget {
  const AutoUpdateChoice({super.key});

  @override
  State<AutoUpdateChoice> createState() => _AutoUpdateChoiceState();
}

class _AutoUpdateChoiceState extends State<AutoUpdateChoice> {
  bool _wifi = true, _mobile = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _wifi = prefs.getBool(AutoUpdate.wifiKey) ?? true;
      _mobile = prefs.getBool(AutoUpdate.mobileKey) ?? false;
    });
  }

  Future<void> _set(String key, bool on) async {
    await (await SharedPreferences.getInstance()).setBool(key, on);
    await _read();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _wifi,
        onChanged: (on) => _set(AutoUpdate.wifiKey, on),
        title: const Text('Mise à jour automatique'),
        subtitle: const Text('En Wi-Fi, sans rien toucher'),
      ),
      if (_wifi)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _mobile,
          onChanged: (on) => _set(AutoUpdate.mobileKey, on),
          title: const Text('Aussi avec les données mobiles'),
          subtitle: const Text('Environ 25 Mo à chaque fois'),
        ),
    ],
  );
}

bool _shown = false;

Future<void> showUpdate(BuildContext context, AppUpdateInfo info) async {
  if (_shown) return;
  _shown = true;
  UpdateDownload.instance.quiet = false;
  try {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => UpdateSheet(info: info),
    );
  } finally {
    _shown = false;
  }
}

/// Télécharger, voir où l'on en est, mettre en pause, installer.
class UpdatePanel extends StatefulWidget {
  const UpdatePanel({
    super.key,
    required this.info,
    this.download,
    this.onHide,
  });
  final AppUpdateInfo info;
  final UpdateDownload? download;

  /// Fermer la feuille sans arrêter le téléchargement.
  final VoidCallback? onHide;

  @override
  State<UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends State<UpdatePanel> {
  late final _download = widget.download ?? UpdateDownload.instance;
  bool _asked = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _download.addListener(_changed);
    unawaited(_download.prepare(widget.info));
  }

  @override
  void dispose() {
    _download.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    // La personne attend devant l'écran : l'installation s'ouvre seule.
    if (_asked && _download.step == UpdateStep.ready) {
      _asked = false;
      unawaited(_install());
    }
  }

  void _start() {
    setState(() => _problem = null);
    _asked = true;
    unawaited(_download.start(widget.info));
  }

  Future<void> _install() async {
    try {
      await _download.install();
    } catch (_) {
      if (mounted) {
        setState(
          () => _problem = 'L’installation ne s’est pas ouverte. Autorise COLOMBE à installer des applications, puis réessaie.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _download;
    final some = d.received > 0 && d.step != UpdateStep.idle;
    final line = switch (d.step) {
      UpdateStep.idle => 'Taille : ${megas(widget.info.sizeBytes)}',
      UpdateStep.loading => [
        '${megas(d.received)} sur ${megas(d.total)}',
        if (d.speed >= 1024) '${megas(d.speed)}/s',
        if (d.left case final left?) leftText(left),
      ].join(' · '),
      UpdateStep.waiting =>
        'Réseau coupé. Ça reprendra tout seul à ${(d.progress * 100).floor()} %.',
      UpdateStep.paused =>
        'En pause à ${(d.progress * 100).floor()} %. Rien n’est perdu.',
      UpdateStep.checking => 'Vérification de sécurité…',
      UpdateStep.ready => 'Téléchargée et vérifiée. Prête à installer.',
      UpdateStep.failed => 'Le téléchargement s’est arrêté. Vérifie la connexion : il reprendra où il en était.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (some) ...[
          Row(
            children: [
              Expanded(
                child: TweenAnimationBuilder(
                  tween: Tween(end: d.progress),
                  duration: const Duration(milliseconds: 300),
                  builder: (_, value, _) => LinearProgressIndicator(
                    value: d.step == UpdateStep.checking ? null : value,
                    minHeight: 9,
                    borderRadius: BorderRadius.circular(9),
                    color: d.step == UpdateStep.waiting
                        ? Nuit.orange
                        : Nuit.aqua,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${(d.progress * 100).floor()} %',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        Text(
          _problem ?? line,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _problem != null || d.step == UpdateStep.failed
                ? Nuit.alerte
                : Nuit.soft,
          ),
        ),
        const SizedBox(height: 14),
        switch (d.step) {
          UpdateStep.idle => EnvolButton(
            label: 'Mettre à jour',
            onPressed: _start,
          ),
          UpdateStep.paused || UpdateStep.failed => EnvolButton(
            label: some ? 'Reprendre' : 'Réessayer',
            onPressed: _start,
          ),
          UpdateStep.ready => EnvolButton(
            label: 'Installer',
            onPressed: _install,
          ),
          UpdateStep.checking => const SizedBox.shrink(),
          UpdateStep.loading || UpdateStep.waiting => Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: d.pause,
                icon: const Icon(Icons.pause_rounded),
                label: const Text('Pause'),
              ),
              if (widget.onHide != null)
                FilledButton.tonalIcon(
                  onPressed: widget.onHide,
                  icon: const Icon(Icons.chat_bubble_rounded),
                  label: const Text('Continuer à écrire'),
                ),
            ],
          ),
        },
      ],
    );
  }
}

class UpdateSheet extends StatelessWidget {
  const UpdateSheet({super.key, required this.info, this.download});
  final AppUpdateInfo info;
  final UpdateDownload? download;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const GlowIcon(
            Icons.rocket_launch_rounded,
            color: Nuit.violet,
            size: 74,
          ),
          const SizedBox(height: 14),
          const GlowTitle('Mise à jour de COLOMBE', size: 24),
          const SizedBox(height: 10),
          UpdatePanel(
            info: info,
            download: download,
            onHide: () => Navigator.pop(context),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    ),
  );
}

/// Une petite ligne en haut de l'application, tant que ça télécharge ou que
/// c'est prêt. La toucher rouvre la feuille.
class UpdateLine extends StatelessWidget {
  const UpdateLine({super.key, this.download, required this.child});
  final UpdateDownload? download;
  final Widget child;

  Widget _line(BuildContext context, UpdateDownload d) {
    final ready = d.step == UpdateStep.ready;
    final percent = (d.progress * 100).floor();
    return Material(
      color: Nuit.raised,
      child: InkWell(
        onTap: () => showUpdate(context, d.info!),
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    Icon(
                      ready
                          ? Icons.check_circle_rounded
                          : Icons.downloading_rounded,
                      size: 20,
                      color: ready ? Nuit.bon : Nuit.aqua,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        ready
                            ? 'Mise à jour prête'
                            : d.step == UpdateStep.waiting
                            ? 'Mise à jour : j’attends le réseau ($percent %)'
                            : 'Mise à jour : $percent %',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      ready ? 'Installer' : 'Voir',
                      style: const TextStyle(
                        color: Nuit.aqua,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              if (!ready)
                LinearProgressIndicator(
                  value: d.progress,
                  minHeight: 3,
                  color: Nuit.aqua,
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = download ?? UpdateDownload.instance;
    return ListenableBuilder(
      listenable: d,
      child: child,
      builder: (context, page) {
        final shown =
            !d.quiet &&
            d.info != null &&
            (d.busy || d.step == UpdateStep.ready);
        final media = MediaQuery.of(context);
        // La même forme dans les deux cas : la page garde son état.
        return Column(
          children: [
            if (shown) _line(context, d) else const SizedBox.shrink(),
            Expanded(
              child: MediaQuery(
                data: shown ? media.removePadding(removeTop: true) : media,
                child: page!,
              ),
            ),
          ],
        );
      },
    );
  }
}

import 'dart:async';

import '../ui.dart';

import '../config/supabase_config.dart';
import '../services/finger_service.dart';
import '../services/lock_service.dart';
import '../utils/ui_helpers.dart';
import 'nuit.dart';

/// Montre « COLOMBE est verrouillée » à l'ouverture et après une minute d'absence.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.user, required this.child});

  /// Rien à verrouiller tant que personne n'est connecté.
  final String? user;
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  late final AppLifecycleListener _lifecycle;
  DateTime? _hiddenAt;
  bool? _locked;
  final _ready = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _hiddenAt = DateTime.now(),
      onShow: () {
        final since = _hiddenAt;
        _hiddenAt = null;
        if (since != null &&
            DateTime.now().difference(since) > const Duration(minutes: 1)) {
          unawaited(_look());
        }
      },
    );
    unawaited(_look());
  }

  Future<void> _look() async {
    final user = widget.user;
    final locked = user != null && await LockService.enabled(user);
    if (!mounted) return;
    _ready.value = locked;
    setState(() => _locked = locked);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _ready.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = widget.user != null && _locked != false;
    return Stack(
      children: [
        // L'application garde son état derrière le verrou, pages ouvertes comprises.
        ExcludeFocus(
          excluding: hidden,
          child: ExcludeSemantics(
            excluding: hidden,
            child: Offstage(offstage: hidden, child: widget.child),
          ),
        ),
        if (hidden)
          // Son propre navigateur : le champ du code a besoin d'une page.
          HeroControllerScope.none(
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute(
                builder: (_) => ValueListenableBuilder(
                  valueListenable: _ready,
                  builder: (_, ready, __) => ready
                      ? LockScreen(
                          user: widget.user!,
                          onOpen: () => setState(() => _locked = false),
                        )
                      : const Scaffold(
                          body: Center(child: CircularProgressIndicator()),
                        ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.user, required this.onOpen});
  final String user;
  final VoidCallback onOpen;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false, _finger = false;

  @override
  void initState() {
    super.initState();
    unawaited(_offerFinger());
  }

  Future<void> _offerFinger() async {
    final can =
        await FingerService.enabled(widget.user) &&
        !await LockService.blocked(widget.user) &&
        await FingerService.available();
    if (!mounted || !can) return;
    setState(() => _finger = true);
    await _useFinger();
  }

  Future<void> _useFinger() async {
    if (_busy || await LockService.blocked(widget.user)) return;
    final good = await FingerService.ask(
      tr('COLOMBE est verrouillée'),
      tr('Écrire le code'),
    );
    if (good && mounted) widget.onOpen();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_busy) return;
    setState(() => _busy = true);
    final good =
        !await LockService.blocked(widget.user) &&
        await LockService.check(widget.user, _code.text);
    final blocked = !good && await LockService.blocked(widget.user);
    if (!mounted) return;
    if (good) return widget.onOpen();
    setState(() {
      _busy = false;
      _code.clear();
      _error = blocked
          ? 'Trop d’essais. Reconnecte-toi avec ton mot de passe.'
          : 'Ce code n’est pas le bon.';
    });
  }

  Future<void> _forgot() async {
    // Le verrou n'est retiré qu'une fois la déconnexion faite.
    try {
      await supabase.auth.signOut();
      await LockService.clear(widget.user);
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Déconnexion impossible. Réessaie.', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              children: [
                const DoveOrb(),
                const SizedBox(height: 16),
                const Text(
                  'COLOMBE est verrouillée',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 18),
                CodeField(controller: _code, onDone: _open),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Nuit.alerte),
                    ),
                  ),
                const SizedBox(height: 18),
                EnvolButton(label: 'Ouvrir', busy: _busy, onPressed: _open),
                if (_finger)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _useFinger,
                      icon: const Icon(Icons.fingerprint_rounded),
                      label: const Text('Ouvrir avec l’empreinte'),
                    ),
                  ),
                TextButton(
                  onPressed: _busy ? null : _forgot,
                  child: const Text('Code oublié ? Se reconnecter'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class CodeField extends StatelessWidget {
  const CodeField({
    super.key,
    required this.controller,
    required this.onDone,
    this.label = 'Code à 6 chiffres',
  });
  final TextEditingController controller;
  final VoidCallback onDone;
  final String label;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: true,
    obscureText: true,
    maxLength: 6,
    keyboardType: TextInputType.number,
    textAlign: TextAlign.center,
    style: const TextStyle(fontSize: 26, letterSpacing: 10),
    onSubmitted: (_) => onDone(),
    decoration: InputDecoration(labelText: tr(label), counterText: tr('')),
  );
}

/// Active, change ou retire le verrou. L'ancien code est toujours demandé.
Future<void> manageLock(BuildContext context, String user) async {
  final enabled = await LockService.enabled(user);
  if (!context.mounted) return;
  Future<String?> ask(String title) => showDialog<String>(
    context: context,
    builder: (_) => _CodeDialog(title: title),
  );
  if (enabled) {
    final old = await ask('Ton code actuel');
    if (old == null) return;
    final good =
        !await LockService.blocked(user) && await LockService.check(user, old);
    if (!context.mounted) return;
    if (!good) {
      showMsg(context, 'Ce code n’est pas le bon.', isError: true);
      return;
    }
    if (await FingerService.available()) {
      final on = await FingerService.enabled(user);
      if (!context.mounted) return;
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Verrou de l’application'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'finger'),
              child: Text(
                on ? 'Ne plus utiliser l’empreinte' : 'Ouvrir avec l’empreinte',
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'clear'),
              child: const Text('Retirer le verrou'),
            ),
          ],
        ),
      );
      if (choice == null || !context.mounted) return;
      if (choice == 'finger') {
        await _setFinger(context, user, !on);
        return;
      }
    }
    await LockService.clear(user);
    if (context.mounted) showMsg(context, 'Verrou retiré.');
    return;
  }
  final code = await ask('Choisis un code');
  if (code == null || !context.mounted) return;
  if (!LockService.valid(code)) {
    showMsg(context, 'Écris exactement 6 chiffres.', isError: true);
    return;
  }
  final again = await ask('Écris-le encore une fois');
  if (again == null || !context.mounted) return;
  if (again != code) {
    showMsg(context, 'Les deux codes sont différents.', isError: true);
    return;
  }
  await LockService.set(user, code);
  final finger = await FingerService.available();
  if (!context.mounted) return;
  if (!finger) {
    showMsg(context, 'Verrou activé sur cet appareil.');
    return;
  }
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Ouvrir aussi avec l’empreinte ?'),
      content: const Text(
        'Toutes les empreintes enregistrées dans ce téléphone pourront ouvrir COLOMBE. Le code marche toujours.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Seulement le code'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Utiliser l’empreinte'),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  if (yes == true) {
    await _setFinger(context, user, true);
  } else {
    showMsg(context, 'Verrou activé sur cet appareil.');
  }
}

/// L'empreinte est essayée une fois avant d'être acceptée.
Future<void> _setFinger(BuildContext context, String user, bool on) async {
  if (on &&
      !await FingerService.ask(tr('Ouvrir avec l’empreinte'), tr('Annuler'))) {
    if (context.mounted) {
      showMsg(context, 'Empreinte non reconnue. Le code reste actif.');
    }
    return;
  }
  await FingerService.set(user, on);
  if (context.mounted) {
    showMsg(
      context,
      on ? 'L’empreinte ouvre COLOMBE.' : 'Seul le code ouvre COLOMBE.',
    );
  }
}

class _CodeDialog extends StatefulWidget {
  const _CodeDialog({required this.title});
  final String title;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _code.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: CodeField(controller: _code, onDone: _done),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: _done, child: const Text('Continuer')),
    ],
  );
}

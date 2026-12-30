import 'dart:async';

import 'ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_config.dart';
import 'screens/feature_hub_page.dart';
import 'screens/login_page.dart';
import 'screens/security_page.dart';
import 'services/crash_service.dart';
import 'services/language_service.dart';
import 'services/notice_service.dart';
import 'services/school_offline.dart';
import 'services/screen_service.dart';
import 'services/theme_service.dart';
import 'services/wallpaper.dart';
import 'widgets/account_gate.dart';
import 'widgets/colombe_brand.dart';
import 'widgets/lock_gate.dart';
import 'widgets/nuit.dart';
import 'widgets/water_ripple.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashService.start();
  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );
  await LanguageService.load();
  await NuitTheme.load();
  await WallpaperService.load();
  await ScreenService.load();
  unawaited(CrashService.send());
  SchoolOffline.start();
  runApp(const ColombeApp());
}

class ColombeApp extends StatefulWidget {
  const ColombeApp({super.key});

  @override
  State<ColombeApp> createState() => _ColombeAppState();
}

class _ColombeAppState extends State<ColombeApp> {
  StreamSubscription<AuthState>? _authSubscription;
  bool _recovering = false;
  int _initialSection = 0;
  Timer? _dressing;

  @override
  void initState() {
    super.initState();
    NuitTheme.choice.addListener(_dress);
    _authSubscription = supabase.auth.onAuthStateChange.listen(
      (event) {
        if (event.event == AuthChangeEvent.signedOut) {
          unawaited(NoticeService.forget());
          unawaited(SchoolOffline.forget());
        }
        if (event.event == AuthChangeEvent.signedIn) {
          unawaited(CrashService.send());
          SchoolOffline.start();
        }
        if (!mounted) return;
        setState(() {
          if (event.event == AuthChangeEvent.signedIn) {
            _initialSection = LoginPage.openSchoolAfterLogin ? 2 : 0;
            LoginPage.openSchoolAfterLogin = false;
          }
          if (event.session == null) _initialSection = 0;
          if (event.event == AuthChangeEvent.passwordRecovery) {
            _recovering = true;
          }
          if (event.session == null) _recovering = false;
        });
      },
      onError: (Object error) {
        if (mounted) setState(() {});
      },
    );
  }

  /// Un nouveau thème : tout l'écran est repeint, puis on revient au profil.
  void _dress() {
    _dressing?.cancel();
    setState(() {
      _initialSection = 3;
      _dressing = Timer(const Duration(milliseconds: 700), () {
        if (mounted) setState(() => _dressing = null);
      });
    });
  }

  @override
  void dispose() {
    NuitTheme.choice.removeListener(_dress);
    _dressing?.cancel();
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_dressing != null) return const _Dressing();
    return ValueListenableBuilder<String>(
      valueListenable: LanguageService.code,
      builder: (context, code, _) => MaterialApp(
        title: appName,
        locale: LanguageService.systemLocale(code),
        supportedLocales: LanguageService.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        theme: colombeTheme(),
        builder: (context, child) => ScreenFit(
          child: LanguageScope(
            code: code,
            child: WaterRipple(
              child: LockGate(
                key: ValueKey(supabase.auth.currentUser?.id),
                user: supabase.auth.currentUser?.id,
                child: child!,
              ),
            ),
          ),
        ),
        home: supabase.auth.currentSession == null
            ? const LoginPage()
            : _recovering
            ? _RecoveryPage(
                onComplete: () => setState(() => _recovering = false),
              )
            : supabase.auth.mfa.getAuthenticatorAssuranceLevel().currentLevel ==
                      AuthenticatorAssuranceLevels.aal1 &&
                  supabase.auth.mfa
                          .getAuthenticatorAssuranceLevel()
                          .nextLevel ==
                      AuthenticatorAssuranceLevels.aal2
            ? SecurityPage(onComplete: () => setState(() {}))
            : AccountGate(
                key: ValueKey(supabase.auth.currentUser?.id),
                child: LockGate(
                  user: supabase.auth.currentUser!.id,
                  child: FeatureHubPage(initialSection: _initialSection),
                ),
              ),
      ),
    );
  }
}

/// La colombe, le temps de changer de thème.
class _Dressing extends StatelessWidget {
  const _Dressing();

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: NuitBackground(
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .7, end: 1),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutBack,
          builder: (_, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: ShaderMask(
            shaderCallback: Nuit.anneau.createShader,
            child: const ColombeDove(size: 96),
          ),
        ),
      ),
    ),
  );
}

class _RecoveryPage extends StatefulWidget {
  const _RecoveryPage({required this.onComplete});
  final VoidCallback onComplete;
  @override
  State<_RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<_RecoveryPage> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_password.text.length < 8 || _password.text != _confirm.text) {
      setState(
        () => _error =
            'Saisissez deux mots de passe identiques de 8 caractères minimum.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.auth.updateUser(UserAttributes(password: _password.text));
      if (mounted) widget.onComplete();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Modification impossible. Demandez un nouveau lien si nécessaire.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Nouveau mot de passe')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _password,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('Mot de passe')),
              ),
              TextField(
                controller: _confirm,
                obscureText: true,
                decoration: InputDecoration(labelText: tr('Confirmer')),
              ),
              if (_error != null) Text(_error!),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: const Text('Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

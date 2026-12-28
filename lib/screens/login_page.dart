import 'dart:async';

import '../ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/language_service.dart';
import '../services/social_login.dart';
import '../utils/ui_helpers.dart';
import '../widgets/language_sheet.dart';
import '../widgets/nuit.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  static bool openSchoolAfterLogin = false;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();

  /// Demandé une seule fois, ici : il protège les moins de 18 ans.
  bool? _adult;
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _busy = false;
  bool _obscurePassword = true;
  bool _creatingAccount = false;
  bool _joinSchool = false;

  void _switch({required bool creating, bool school = false}) {
    LoginPage.openSchoolAfterLogin = school;
    setState(() {
      _creatingAccount = creating;
      _joinSchool = school;
    });
  }

  Future<void> _resetPassword() async {
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      showMsg(context, 'Saisissez votre adresse e-mail.', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await supabase.auth.resetPasswordForEmail(email);
      if (mounted) {
        showMsg(
          context,
          'Si ce compte existe, un lien de récupération a été envoyé.',
        );
      }
    } on AuthException catch (e) {
      if (mounted) showMsg(context, _friendlyAuthError(e), isError: true);
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Envoi impossible. Réessayez.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_findGoogle());
  }

  @override
  void dispose() {
    _displayNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  String _friendlyAuthError(AuthException e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('invalid login credentials')) {
      return 'Adresse e-mail ou mot de passe incorrect.';
    }
    if (msg.contains('email not confirmed')) {
      return 'Ouvre d’abord l’e-mail reçu de COLOMBE et touche le lien. Regarde aussi dans les indésirables.';
    }
    if (msg.contains('rate limit') || msg.contains('security purposes')) {
      return _google
          ? 'Trop de demandes par e-mail en ce moment. Continue avec Google, ou réessaie dans une heure.'
          : 'Trop de demandes par e-mail en ce moment. Réessaie dans une heure.';
    }
    if (msg.contains('signups not allowed')) {
      return 'Les inscriptions ne sont pas encore activées. Réessayez plus tard.';
    }
    if (msg.contains('already registered') ||
        msg.contains('already been registered')) {
      return 'Cette adresse e-mail possède déjà un compte. Connectez-vous.';
    }
    if (msg.contains('password should be at least')) {
      return 'Choisissez un mot de passe plus long.';
    }
    return e.message;
  }

  bool _google = false;

  Future<void> _findGoogle() async {
    final ready = await SocialLogin.googleReady();
    if (mounted && ready) setState(() => _google = true);
  }

  Future<void> _withGoogle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await SocialLogin.google()) throw StateError('ouverture');
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Google ne s’ouvre pas. Réessaie, ou utilise ton adresse e-mail.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _busy) return;
    setState(() => _busy = true);

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    try {
      if (_creatingAccount) {
        final response = await supabase.auth.signUp(
          email: email,
          password: password,
          data: {
            'display_name': _displayNameController.text.trim(),
            'adult': _adult,
          },
        );
        if (mounted) {
          showMsg(
            context,
            response.session == null
                ? 'Compte créé. Vérifiez votre e-mail pour confirmer l’adresse, puis connectez-vous.'
                : 'Compte créé. Bienvenue sur COLOMBE !',
          );
        }
      } else {
        await supabase.auth.signInWithPassword(
          email: email,
          password: password,
        );
      }
    } on AuthException catch (e) {
      if (mounted) showMsg(context, _friendlyAuthError(e), isError: true);
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Connexion impossible. Vérifiez Internet et le serveur.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: DoveOrb()),
                  const SizedBox(height: 6),
                  const Text(
                    appName,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 34,
                      letterSpacing: 6,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Le savoir prend son envol.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: Nuit.fort70),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Nuit.panel,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: Nuit.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _joinSchool
                              ? 'Rejoindre mon école'
                              : _creatingAccount
                              ? 'Nouveau compte'
                              : 'Bienvenue',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (_joinSchool)
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Text(
                              'Crée ton compte, puis choisis ton pays et ton école.',
                              style: TextStyle(color: Nuit.soft),
                            ),
                          ),
                        const SizedBox(height: 14),
                        if (_creatingAccount) ...[
                          TextFormField(
                            controller: _displayNameController,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            maxLength: 60,
                            decoration: InputDecoration(
                              labelText: translate(context, 'Nom affiché'),
                              prefixIcon: const Icon(Icons.person_outline),
                              counterText: tr(''),
                            ),
                            validator: (value) {
                              if (_creatingAccount &&
                                  (value?.trim().isEmpty ?? true)) {
                                return 'Entrez le nom affiché dans votre profil.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          FormField<bool>(
                            validator: (_) =>
                                _adult == null ? 'Choisis ton âge.' : null,
                            builder: (field) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SegmentedButton<bool>(
                                  emptySelectionAllowed: true,
                                  showSelectedIcon: false,
                                  segments: const [
                                    ButtonSegment(
                                      value: false,
                                      label: Text('Moins de 18 ans'),
                                    ),
                                    ButtonSegment(
                                      value: true,
                                      label: Text('18 ans ou plus'),
                                    ),
                                  ],
                                  selected: {?_adult},
                                  onSelectionChanged: (choice) => setState(() {
                                    _adult = choice.firstOrNull;
                                    field.didChange(_adult);
                                  }),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    field.errorText ?? 'Les adultes se trouvent par leur nom et s’écrivent. Avant 18 ans, seule ton école te voit.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: field.hasError
                                          ? Nuit.alerte
                                          : Nuit.soft,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: translate(context, 'Adresse e-mail'),
                            prefixIcon: const Icon(Icons.email_outlined),
                          ),
                          validator: (value) {
                            final v = value?.trim() ?? '';
                            if (v.isEmpty || !v.contains('@')) {
                              return 'Entrez une adresse e-mail valide.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: translate(context, 'Mot de passe'),
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility
                                    : Icons.visibility_off,
                              ),
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                            ),
                          ),
                          validator: (value) {
                            final minimum = _creatingAccount ? 8 : 6;
                            if (value == null || value.length < minimum) {
                              return 'Minimum $minimum caractères.';
                            }
                            return null;
                          },
                        ),
                        if (_creatingAccount) ...[
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _confirmPasswordController,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              labelText: tr('Confirmer le mot de passe'),
                              prefixIcon: const Icon(Icons.lock_outline),
                            ),
                            validator: (value) {
                              if (_creatingAccount &&
                                  value != _passwordController.text) {
                                return 'Les mots de passe ne correspondent pas.';
                              }
                              return null;
                            },
                          ),
                        ],
                        const SizedBox(height: 18),
                        EnvolButton(
                          label: translate(
                            context,
                            _creatingAccount
                                ? 'Créer mon compte'
                                : 'Se connecter',
                          ),
                          busy: _busy,
                          onPressed: _submit,
                        ),
                        if (!_creatingAccount)
                          TextButton(
                            onPressed: _busy ? null : _resetPassword,
                            child: Text(
                              translate(context, 'Mot de passe oublié'),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'ou continuer avec',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Nuit.soft),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (name, letter, color, ink) in const [
                        ('Google', 'G', Color(0xFFD93025), Colors.white),
                        ('Facebook', 'f', Color(0xFF0B63D6), Colors.white),
                        ('Microsoft', 'M', Color(0xFF107C41), Colors.white),
                        ('Apple', 'A', Colors.white, Colors.black),
                      ])
                        SizedBox(
                          width: 158,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: color,
                              foregroundColor: ink,
                              minimumSize: const Size(0, 50),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            icon: Text(
                              letter,
                              style: TextStyle(
                                color: ink,
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            label: FittedBox(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name),
                                  if (name != 'Google' || !_google)
                                    const Text(
                                      'bientôt',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                ],
                              ),
                            ),
                            onPressed: name == 'Google' && _google
                                ? (_busy ? null : _withGoogle)
                                : () => showMsg(
                                    context,
                                    '$name arrive bientôt. Utilise ton adresse e-mail.',
                                  ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => showLanguages(context),
                    icon: const Icon(Icons.language_rounded, size: 18),
                    label: Text.user(
                      LanguageService.languages[LanguageService.code.value]!,
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _switch(creating: !_creatingAccount),
                    child: Text(
                      translate(
                        context,
                        _creatingAccount
                            ? 'J’ai déjà un compte · Se connecter'
                            : 'Pas encore de compte ? Créer un compte',
                      ),
                    ),
                  ),
                  if (!_joinSchool)
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _switch(creating: true, school: true),
                      icon: const Icon(Icons.school_rounded),
                      label: const Text('Rejoindre une école'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

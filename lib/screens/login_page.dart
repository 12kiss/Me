import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/language_service.dart';
import '../services/theme_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_brand.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  static bool openSchoolAfterLogin = false;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _busy = false;
  bool _obscurePassword = true;
  bool _creatingAccount = false;
  bool _showForm = false;

  void _openForm({bool school = false}) {
    LoginPage.openSchoolAfterLogin = school;
    setState(() {
      _showForm = true;
      _creatingAccount = school;
    });
  }

  Widget _welcome() => Scaffold(
    body: ColombeWelcomeBackground(
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(26),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 390),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 30),
                  const Center(child: ColombeDove(size: 112)),
                  const SizedBox(height: 10),
                  const Text(
                    'COLOMBE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 38,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Communiquer. Apprendre.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 19),
                  ),
                  const SizedBox(height: 56),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF48DAE0),
                      foregroundColor: const Color(0xFF092131),
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _openForm,
                    icon: const Icon(Icons.chat_bubble_outline_rounded),
                    label: const Text(
                      'Messagerie',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => _openForm(school: true),
                    icon: const Icon(Icons.school_outlined),
                    label: const Text(
                      'Rejoindre une école',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 34),
                  TextButton(
                    onPressed: _openForm,
                    child: const Text(
                      'Se connecter',
                      style: TextStyle(
                        color: Colors.white,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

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
      return 'Veuillez confirmer votre adresse e-mail avant de vous connecter.';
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
          data: {'display_name': _displayNameController.text.trim()},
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
  Widget build(BuildContext context) {
    if (!_showForm) return _welcome();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() {
                          _showForm = false;
                          LoginPage.openSchoolAfterLogin = false;
                        }),
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: const Text('Retour à l’accueil'),
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      height: 190,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors:
                              Theme.of(context)
                                  .extension<ColombePalette>()
                                  ?.header ??
                              ColombeTheme.midnight.theme
                                  .extension<ColombePalette>()!
                                  .header,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ColombeDove(size: 68),
                          SizedBox(height: 10),
                          Text(
                            appName,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 2,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Communiquer · Apprendre',
                            style: TextStyle(
                              color: Color(0xFF65E3E3),
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Votre espace pour communiquer et apprendre',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 28),
                    if (_creatingAccount) ...[
                      TextFormField(
                        controller: _displayNameController,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        maxLength: 60,
                        decoration: InputDecoration(
                          labelText: translate(context, 'Nom affiché'),
                          prefixIcon: const Icon(Icons.person_outline),
                          border: const OutlineInputBorder(),
                          filled: true,
                          counterText: '',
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
                    ],
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: translate(context, 'Adresse e-mail'),
                        prefixIcon: const Icon(Icons.email_outlined),
                        border: const OutlineInputBorder(),
                        filled: true,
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
                        border: const OutlineInputBorder(),
                        filled: true,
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
                        decoration: const InputDecoration(
                          labelText: 'Confirmer le mot de passe',
                          prefixIcon: Icon(Icons.lock_outline),
                          border: OutlineInputBorder(),
                          filled: true,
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
                    const SizedBox(height: 22),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: _busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              translate(
                                context,
                                _creatingAccount
                                    ? 'Créer mon compte'
                                    : 'Se connecter',
                              ),
                            ),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(
                              () => _creatingAccount = !_creatingAccount,
                            ),
                      child: Text(
                        translate(
                          context,
                          _creatingAccount
                              ? 'J’ai déjà un compte · Se connecter'
                              : 'Pas encore de compte ? Créer un compte',
                        ),
                      ),
                    ),
                    if (!_creatingAccount)
                      TextButton(
                        onPressed: _busy ? null : _resetPassword,
                        child: Text(translate(context, 'Mot de passe oublié')),
                      ),
                    const SizedBox(height: 8),
                    const Text(
                      'Jusqu’à $maxAuthorizedMembers comptes peuvent être créés.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const ThemePicker(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

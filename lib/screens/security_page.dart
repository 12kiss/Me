import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key, this.onComplete});
  final VoidCallback? onComplete;

  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  final _code = TextEditingController();
  String? _factor;
  String? _secret;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final factors = supabase.auth.currentUser?.factors ?? [];
    final verified = factors.where((f) => f.status == FactorStatus.verified);
    final totp = verified.where((f) => f.factorType == FactorType.totp);
    _factor = (totp.isNotEmpty ? totp.first : verified.firstOrNull)?.id;
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _enroll() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await supabase.auth.mfa.enroll(issuer: 'COLOMBE');
      if (mounted) {
        setState(() {
          _factor = result.id;
          _secret = result.totp!.secret;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Activation impossible. Vérifiez la configuration Supabase.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code) || _factor == null) {
      setState(() => _error = 'Saisissez le code à six chiffres.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.auth.mfa.challengeAndVerify(
        factorId: _factor!,
        code: code,
      );
      if (!mounted) return;
      _secret = null;
      if (widget.onComplete != null) {
        widget.onComplete!();
      } else {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Code invalide ou expiré. Réessayez.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sécurité du compte')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'La double authentification protège les actions administratives.',
              ),
              const SizedBox(height: 16),
              if (_factor == null)
                FilledButton(
                  onPressed: _busy ? null : _enroll,
                  child: const Text(
                    'Configurer une application d’authentification',
                  ),
                ),
              if (_secret != null) ...[
                const Text(
                  'Ajoutez un compte TOTP dans votre application d’authentification avec cette clé. Gardez-la privée.',
                ),
                SelectableText(_secret!),
              ],
              if (_factor != null) ...[
                TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Code à six chiffres',
                  ),
                ),
                FilledButton(
                  onPressed: _busy ? null : _verify,
                  child: const Text('Vérifier le code'),
                ),
              ],
              if (_error != null) Text(_error!),
              if (widget.onComplete != null)
                TextButton(
                  onPressed: () => supabase.auth.signOut(),
                  child: const Text('Se déconnecter'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/supabase_config.dart';
import '../widgets/nuit.dart';
import '../widgets/qr_code.dart';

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
  String? _link;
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
      // Un premier essai pas terminé reste enregistré et bloque le suivant.
      final user = (await supabase.auth.getUser()).user;
      for (final factor in user?.factors ?? const <Factor>[]) {
        if (factor.factorType != FactorType.totp) continue;
        if (factor.status == FactorStatus.verified) {
          if (mounted) setState(() => _factor = factor.id);
          return;
        }
        await supabase.auth.mfa.unenroll(factor.id);
      }
      final result = await supabase.auth.mfa.enroll(
        issuer: 'COLOMBE',
        friendlyName: 'COLOMBE ${DateTime.now().millisecondsSinceEpoch}',
      );
      if (mounted) {
        setState(() {
          _factor = result.id;
          _secret = result.totp!.secret;
          _link = result.totp!.uri;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Activation impossible. Vérifie ta connexion, puis réessaie.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _secret!));
    if (mounted) _say('Clé copiée.');
  }

  Future<void> _open() async {
    final link = Uri.tryParse(_link ?? '');
    var opened = false;
    if (link != null && link.scheme == 'otpauth') {
      try {
        opened = await launchUrl(link, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && mounted) {
      _say('Aucune application trouvée. Installez-en une ou copiez la clé.');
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
    appBar: AppBar(title: const GlowTitle('Sécurité')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: GlowIcon(
                  Icons.shield_moon_rounded,
                  color: Nuit.vert,
                  size: 92,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'La direction d’une école protège les données des élèves. Il faut donc un deuxième code pour y entrer.',
              ),
              const SizedBox(height: 16),
              if (_factor == null)
                EnvolButton(
                  label: 'Activer la double vérification',
                  busy: _busy,
                  onPressed: _enroll,
                ),
              if (_secret != null) ...[
                const Text(
                  '1. Installe Google Authenticator sur ton téléphone.\n'
                  '2. Dans Google Authenticator, touche + puis « Scanner un code QR ».\n'
                  '3. Scanne ce carré.\n'
                  '4. Écris en bas les 6 chiffres affichés.',
                ),
                const SizedBox(height: 14),
                if (_link != null) Center(child: QrCode(data: _link!)),
                const SizedBox(height: 14),
                const Text(
                  'Tu es déjà sur ton téléphone ? Utilise un bouton :',
                ),
                const SizedBox(height: 8),
                SelectableText(
                  _secret!,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _copy,
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('Copier la clé'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _open,
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: const Text('Ouvrir l’application'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Ne montre ce carré et cette clé à personne. Garde la clé en lieu sûr : sans elle et sans ton téléphone, tu ne pourras plus entrer dans ton compte.',
                ),
                const SizedBox(height: 12),
              ],
              if (_factor != null) ...[
                TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Code à six chiffres',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy ? null : _verify,
                  child: const Text('Vérifier le code'),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFFF8A93)),
                  ),
                ),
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

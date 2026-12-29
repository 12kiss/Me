import 'dart:async';

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';

import '../ui.dart';

import '../services/account_service.dart';
import '../services/contact_service.dart';
import '../widgets/adult_ask.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';
import 'add_device_page.dart';
import 'phone_contacts.dart';
import 'security_page.dart';
import 'notices_page.dart';

/// « Mon compte » : modifier, sécuriser, récupérer ses données, mettre en pause, supprimer.
class AccountPage extends StatefulWidget {
  const AccountPage({
    super.key,
    required this.displayName,
    this.api = const SupabaseAccountApi(),
    this.onNameChanged,
  });
  final String displayName;
  final AccountApi api;
  final ValueChanged<String>? onNameChanged;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late String _name = widget.displayName;
  AccountInfo? _info;
  Listing? _listing;
  String? _error;
  bool _busy = false;

  AccountApi get _api => widget.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _loadListing() async {
    try {
      final listing = await ContactService.myListing();
      if (mounted) setState(() => _listing = listing);
    } catch (_) {
      // Le reste du compte s'affiche sans ce réglage.
    }
  }

  Future<void> _load() async {
    unawaited(_loadListing());
    try {
      final info = await _api.load();
      if (mounted) {
        setState(() {
          _info = info;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = AccountService.friendlyError(error));
    }
  }

  /// Exécute une action, affiche son résultat, puis relit l'état réel du serveur.
  Future<bool> _run(Future<void> Function() action, String done) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await action();
      await _load();
      if (mounted) showMsg(context, done);
      return true;
    } catch (error) {
      if (mounted) {
        showMsg(context, AccountService.friendlyError(error), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _findable(bool on) async {
    if (on && await askAdult(context) != true) return;
    if (!mounted) return;
    await _run(
      () => on
          ? ContactService.setFindable(adult: true)
          : ContactService.hideMyName(),
      'Réglage enregistré.',
    );
  }

  Future<String?> _ask({
    required String title,
    required String label,
    String initial = '',
    String? help,
    String action = 'Enregistrer',
    bool secret = false,
    TextInputType? keyboard,
    String? Function(String)? validate,
  }) => showDialog<String>(
    context: context,
    builder: (_) => _AskDialog(
      title: title,
      label: label,
      initial: initial,
      help: help,
      action: action,
      secret: secret,
      keyboard: keyboard,
      validate: validate,
    ),
  );

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  /// Demande le mot de passe (ou le code TOTP) avant une action sensible.
  Future<bool> _proveIdentity() async {
    final twoStep = _api.hasTwoStep;
    final secret = await _ask(
      title: 'Confirmez votre identité',
      label: twoStep ? 'Code à six chiffres' : 'Mot de passe actuel',
      help: twoStep
          ? 'Ouvrez votre application d’authentification.'
          : 'Cette vérification protège votre compte.',
      action: 'Continuer',
      secret: !twoStep,
      keyboard: twoStep ? TextInputType.number : null,
      validate: (value) => value.isEmpty ? 'Ce champ est obligatoire.' : null,
    );
    if (secret == null || !mounted) return false;
    setState(() => _busy = true);
    try {
      await _api.confirmIdentity(secret);
      return mounted;
    } catch (error) {
      if (mounted) {
        showMsg(context, AccountService.friendlyError(error), isError: true);
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editName() async {
    final value = await _ask(
      title: 'Modifier mon nom',
      label: 'Nom affiché',
      initial: _name,
      help: 'Le nom inscrit sur les bulletins est géré par l’école.',
      validate: AccountService.nameError,
    );
    if (value == null) return;
    final name = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (await _run(() => _api.setDisplayName(name), 'Votre nom est modifié.')) {
      widget.onNameChanged?.call(name);
      if (mounted) setState(() => _name = name);
    }
  }

  Future<void> _editUsername() async {
    final value = await _ask(
      title: 'Nom d’utilisateur',
      label: 'Nom d’utilisateur',
      initial: _info?.username ?? '',
      help: 'De 5 à 30 lettres sans accent, chiffres ou points.',
      validate: AccountService.usernameError,
    );
    if (value == null) return;
    await _run(
      () => _api.setUsername(AccountService.cleanUsername(value)),
      'Nom d’utilisateur modifié.',
    );
  }

  Future<void> _editEmail() async {
    if (!await _proveIdentity()) return;
    final value = await _ask(
      title: 'Changer d’adresse e-mail',
      label: 'Nouvelle adresse',
      help: 'Un lien de confirmation est envoyé. L’adresse change après la confirmation.',
      action: 'Envoyer le lien',
      keyboard: TextInputType.emailAddress,
      validate: AccountService.emailError,
    );
    if (value == null) return;
    await _run(
      () => _api.changeEmail(value.trim()),
      'Vérifiez vos e-mails pour confirmer le changement.',
    );
  }

  Future<void> _editPassword() async {
    if (!await _proveIdentity()) return;
    final value = await _ask(
      title: 'Changer de mot de passe',
      label: 'Nouveau mot de passe',
      help: 'Au moins 8 caractères.',
      secret: true,
      validate: AccountService.passwordError,
    );
    if (value == null) return;
    await _run(() => _api.changePassword(value), 'Mot de passe modifié.');
  }

  Future<void> _editCountry() async {
    List<Map<String, dynamic>> rows;
    try {
      rows = await _api.countries();
    } catch (error) {
      if (mounted) {
        showMsg(context, AccountService.friendlyError(error), isError: true);
      }
      return;
    }
    if (!mounted) return;
    final code = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Mon pays'),
        children: [
          for (final row in rows)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, row['code'].toString()),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(row['name'].toString()),
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, ''),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Ne pas indiquer'),
            ),
          ),
        ],
      ),
    );
    if (code == null) return;
    await _run(
      () => _api.setCountry(code.isEmpty ? null : code),
      'Pays enregistré.',
    );
  }

  Future<void> _export() async {
    if (!await _proveIdentity()) return;
    await _run(() async {
      final data = await _api.exportData();
      await FilePicker.saveFile(
        fileName: 'colombe-mes-donnees.json',
        bytes: Uint8List.fromList(
          utf8.encode(const JsonEncoder.withIndent('  ').convert(data)),
        ),
      );
    }, 'Copie de vos données préparée.');
  }

  Future<void> _pause() async {
    if (!await _confirm(
      'Mettre mon compte en pause ?',
      'Vous ne recevrez plus de messages. Rien n’est effacé et vous pourrez revenir quand vous voulez.',
      'Mettre en pause',
    )) {
      return;
    }
    if (await _run(() => _api.pause(true), 'Compte en pause.')) await _close();
  }

  Future<void> _delete() async {
    final reason = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const DeleteAccountPage()),
    );
    if (reason == null || !mounted || !await _proveIdentity()) return;
    if (await _run(
      () => _api.requestDeletion(reason),
      'Suppression programmée dans 30 jours.',
    )) {
      await _close();
    }
  }

  Future<void> _close() async {
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    await AccountService.refresh(_api);
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        Material(
          color: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      ],
    ),
  );

  Widget _row(
    IconData icon,
    String title,
    String value,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    final color = danger ? Theme.of(context).colorScheme.error : null;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(title, style: TextStyle(color: color)),
      subtitle: Text(value),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: _busy ? null : onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon compte')),
      body: info == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('Réessayer'),
                        ),
                      ],
                    ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    _section('Mes informations', [
                      _row(Icons.person_outline, 'Nom', _name, _editName),
                      _row(
                        Icons.phone_outlined,
                        'Numéro et contacts',
                        'Pour être trouvé par vos proches',
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const PhoneContactsPage(),
                          ),
                        ),
                      ),
                      _row(
                        Icons.alternate_email,
                        'Nom d’utilisateur',
                        info.username == null
                            ? 'À choisir'
                            : '@${info.username}',
                        _editUsername,
                      ),
                      _row(
                        Icons.mail_outline,
                        'Adresse e-mail',
                        _api.email,
                        _editEmail,
                      ),
                      _row(
                        Icons.public,
                        'Pays',
                        info.countryCode ?? 'Non indiqué',
                        _editCountry,
                      ),
                    ]),
                    _section('Connexion et sécurité', [
                      _row(
                        Icons.lock_outline,
                        'Mot de passe',
                        'Le changer',
                        _editPassword,
                      ),
                      _row(
                        Icons.verified_user_outlined,
                        'Vérification en deux étapes',
                        _api.hasTwoStep ? 'Activée' : 'Désactivée',
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const SecurityPage(),
                          ),
                        ).then((_) => _load()),
                      ),
                      _row(
                        Icons.devices_outlined,
                        'Appareils connectés',
                        'Voir et déconnecter',
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => DevicesPage(api: _api),
                          ),
                        ),
                      ),
                    ]),
                    _section('Confidentialité', [
                      if (_listing case final listing? when !listing.pupil)
                        SwitchListTile(
                          secondary: const Icon(Icons.person_search_rounded),
                          title: const Text('Être trouvé par mon nom'),
                          subtitle: const Text(
                            'Dans la barre de recherche. Votre numéro et votre e-mail restent cachés.',
                          ),
                          value: listing.byName,
                          onChanged: _busy ? null : _findable,
                        ),
                      SwitchListTile(
                        secondary: const Icon(Icons.person_add_alt_1_outlined),
                        title: const Text('Recevoir des messages d’inconnus'),
                        subtitle: const Text(
                          'Si vous le désactivez, seule votre école peut vous écrire en premier.',
                        ),
                        value: info.acceptRequests,
                        onChanged: _busy
                            ? null
                            : (value) => _run(
                                () => _api.setAcceptRequests(value),
                                'Réglage enregistré.',
                              ),
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.visibility_outlined),
                        title: const Text('Montrer quand je suis en ligne'),
                        subtitle: const Text(
                          'Si vous le cachez, vous ne voyez plus celui des autres.',
                        ),
                        value: info.showPresence,
                        onChanged: _busy
                            ? null
                            : (value) => _run(
                                () => _api.setPrivacy(showPresence: value),
                                'Réglage enregistré.',
                              ),
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.done_all_rounded),
                        title: const Text('Confirmations de lecture'),
                        subtitle: const Text(
                          'Fonctionne dans les deux sens, en discussion privée.',
                        ),
                        value: info.readReceipts,
                        onChanged: _busy
                            ? null
                            : (value) => _run(
                                () => _api.setPrivacy(readReceipts: value),
                                'Réglage enregistré.',
                              ),
                      ),
                      _row(
                        Icons.block_outlined,
                        'Personnes bloquées',
                        'Voir et débloquer',
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => BlockedPage(api: _api),
                          ),
                        ),
                      ),
                    ]),
                    _section('Notifications', [
                      _row(
                        Icons.notifications_outlined,
                        'Réglages des notifications',
                        'Messages, cours, devoirs, frais et rappels',
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const NoticeSettingsPage(),
                          ),
                        ),
                      ),
                    ]),
                    _section('Mes données', [
                      _row(
                        Icons.download_outlined,
                        'Télécharger mes informations',
                        'Profil, messages, assistant, cotes et bulletins publiés',
                        _export,
                      ),
                    ]),
                    _section('Quitter', [
                      _row(
                        Icons.pause_circle_outline,
                        'Mettre mon compte en pause',
                        'Rien n’est effacé',
                        _pause,
                      ),
                      _row(
                        Icons.delete_outline_rounded,
                        'Supprimer mon compte',
                        '30 jours pour changer d’avis',
                        _delete,
                        danger: true,
                      ),
                    ]),
                  ],
                ),
              ),
            ),
    );
  }
}

class _AskDialog extends StatefulWidget {
  const _AskDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.action,
    required this.secret,
    this.help,
    this.keyboard,
    this.validate,
  });
  final String title;
  final String label;
  final String initial;
  final String action;
  final bool secret;
  final String? help;
  final TextInputType? keyboard;
  final String? Function(String)? validate;

  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  late final _value = TextEditingController(text: widget.initial);
  late bool _hidden = widget.secret;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _submit() {
    final error = widget.validate?.call(_value.text);
    if (error != null) {
      setState(() => _error = error);
    } else {
      Navigator.pop(context, _value.text);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _value,
      autofocus: true,
      obscureText: _hidden,
      autocorrect: false,
      keyboardType: widget.keyboard,
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        labelText: tr(widget.label),
        helperText: tr(widget.help),
        helperMaxLines: 3,
        errorText: tr(_error),
        errorMaxLines: 3,
        suffixIcon: widget.secret
            ? IconButton(
                tooltip: tr(_hidden ? 'Afficher' : 'Masquer'),
                onPressed: () => setState(() => _hidden = !_hidden),
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
              )
            : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: _submit, child: Text(widget.action)),
    ],
  );
}

class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage({super.key});

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  static const _reasons = [
    'Je préfère ne pas le dire',
    'Je n’utilise plus COLOMBE',
    'J’ai un autre compte',
    'Je m’inquiète pour mes données',
    'Quelqu’un me dérange',
    'L’application est trop lente',
  ];
  String _reason = _reasons.first;
  bool _understood = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Supprimer mon compte')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Ce qui se passe',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            for (final line in const [
              'Dès maintenant, vous ne recevez plus de messages.',
              'Pendant 30 jours, vous pouvez revenir et tout récupérer.',
              'Ensuite, votre profil, votre photo et vos fichiers sont effacés.',
              'Vous quittez vos groupes. Vos anciens messages restent chez vos contacts, signés « Compte supprimé ».',
              'Les notes et bulletins restent dans le registre de l’école.',
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  '),
                    Expanded(child: Text(line)),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              initialValue: _reason,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Pourquoi partez-vous ? (facultatif)'),
              ),
              items: [
                for (final reason in _reasons)
                  DropdownMenuItem(value: reason, child: Text(reason)),
              ],
              onChanged: (value) =>
                  setState(() => _reason = value ?? _reasons.first),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _understood,
              onChanged: (value) =>
                  setState(() => _understood = value ?? false),
              title: const Text(
                'J’ai compris que l’effacement est définitif après 30 jours.',
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
                padding: const EdgeInsets.all(16),
              ),
              onPressed: _understood
                  ? () => Navigator.pop(context, _reason)
                  : null,
              child: const Text('Continuer la suppression'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Garder mon compte'),
            ),
          ],
        ),
      ),
    ),
  );
}

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key, required this.api});
  final AccountApi api;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  late Future<List<DeviceSession>> _sessions = widget.api.sessions();
  bool _busy = false;

  Future<void> _do(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showMsg(context, 'Appareil déconnecté.');
    } catch (error) {
      if (mounted) {
        showMsg(context, AccountService.friendlyError(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _sessions = widget.api.sessions();
        });
      }
    }
  }

  Widget _add() => GlowRow(
    icon: Icons.add_to_home_screen_rounded,
    color: Nuit.cyan,
    title: 'Ajouter un appareil',
    subtitle: 'Téléphone, tablette ou ordinateur',
    onTap: () async {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => AddDevicePage(email: widget.api.email),
        ),
      );
      if (mounted) {
        setState(() => _sessions = widget.api.sessions());
      }
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const GlowTitle('Appareils connectés')),
    body: FutureBuilder<List<DeviceSession>>(
      future: _sessions,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _add(),
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Liste indisponible pour le moment.',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );
        }
        final rows = snapshot.data;
        if (rows == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _add(),
            const SizedBox(height: 10),
            for (final device in rows)
              GlowRow(
                icon: Icons.devices_rounded,
                color: device.current ? Nuit.vert : Nuit.rose,
                title: device.current ? 'Cet appareil' : device.label,
                subtitle: device.current
                    ? 'Actif maintenant'
                    : device.lastUsed == null
                    ? 'Date inconnue'
                    : 'Utilisé le ${DateFormat('dd/MM/yyyy à HH:mm').format(device.lastUsed!)}',
                trailing: device.current
                    ? null
                    : TextButton(
                        onPressed: _busy
                            ? null
                            : () => _do(
                                () => widget.api.revokeSession(device.id),
                              ),
                        child: const Text('Déconnecter'),
                      ),
              ),
            if (rows.length > 1)
              Padding(
                padding: const EdgeInsets.all(12),
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _do(widget.api.signOutOthers),
                  child: const Text('Déconnecter tous les autres'),
                ),
              ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Un appareil déconnecté peut rester ouvert jusqu’à une heure. Si vous ne le reconnaissez pas, changez aussi votre mot de passe.',
              ),
            ),
          ],
        );
      },
    ),
  );
}

class BlockedPage extends StatefulWidget {
  const BlockedPage({super.key, required this.api});
  final AccountApi api;

  @override
  State<BlockedPage> createState() => _BlockedPageState();
}

class _BlockedPageState extends State<BlockedPage> {
  late Future<List<Map<String, dynamic>>> _rows = widget.api.blocked();

  Future<void> _unblock(String id) async {
    try {
      await widget.api.unblock(id);
      if (mounted) showMsg(context, 'Personne débloquée.');
    } catch (error) {
      if (mounted) {
        showMsg(context, AccountService.friendlyError(error), isError: true);
      }
    }
    if (mounted) setState(() => _rows = widget.api.blocked());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Personnes bloquées')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _rows,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Liste indisponible pour le moment.'),
          );
        }
        final rows = snapshot.data;
        if (rows == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (rows.isEmpty) {
          return const Center(child: Text('Vous n’avez bloqué personne.'));
        }
        return ListView(
          children: [
            for (final row in rows)
              ListTile(
                leading: const Icon(Icons.block_outlined),
                title: Text(row['display_name'].toString()),
                trailing: TextButton(
                  onPressed: () => _unblock(row['id'].toString()),
                  child: const Text('Débloquer'),
                ),
              ),
          ],
        );
      },
    ),
  );
}

import '../ui.dart';

import 'package:url_launcher/url_launcher.dart';

import '../services/contact_service.dart';
import '../services/contacts_reader.dart';
import '../services/phone_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';
import 'private_chat.dart';

/// Donner son numéro (sans nom), ou enregistrer celui de quelqu'un.
/// Renvoie le contact enregistré, ou un contact sans nom pour son propre numéro.
Future<PhoneContact?> showPhoneSheet(
  BuildContext context, {
  bool mine = false,
  String? current,
}) => showModalBottomSheet<PhoneContact>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => PhoneSheet(mine: mine, current: current),
);

class PhoneSheet extends StatefulWidget {
  const PhoneSheet({
    super.key,
    this.mine = false,
    this.current,
    this.countries = PhoneService.countries,
    this.save = PhoneService.save,
    this.setMine = PhoneService.setMine,
  });
  final bool mine;
  final String? current;
  final Future<List<Map<String, dynamic>>> Function() countries;
  final Future<PhoneContact> Function(String name, String phone) save;
  final Future<void> Function(String? phone) setMine;

  @override
  State<PhoneSheet> createState() => _PhoneSheetState();
}

class _PhoneSheetState extends State<PhoneSheet> {
  final _name = TextEditingController();
  late final _phone = TextEditingController(text: widget.current);
  List<Map<String, dynamic>> _countries = const [
    {'code': 'CD', 'name': 'RD Congo', 'dial_code': '+243'},
  ];
  String _country = 'CD';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final found = await widget.countries();
      if (mounted && found.any((c) => c['code'] == _country)) {
        setState(() => _countries = found);
      }
    } catch (_) {
      // L'indicatif de la RD Congo reste proposé.
    }
  }

  Future<void> _run(Future<PhoneContact?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await action();
      if (mounted) Navigator.pop(context, result);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = PhoneService.friendlyError(error);
        });
      }
    }
  }

  void _save() {
    final dial = _countries
        .firstWhere((c) => c['code'] == _country)['dial_code']
        .toString();
    final phone = PhoneService.normalize(_phone.text, dial);
    if (!widget.mine && _name.text.trim().isEmpty) {
      setState(() => _error = 'Écrivez un nom.');
    } else if (phone == null) {
      setState(() => _error = 'Ce numéro n’est pas correct.');
    } else {
      _run(() async {
        if (!widget.mine) return widget.save(_name.text.trim(), phone);
        await widget.setMine(phone);
        return PhoneContact(name: '', phone: phone);
      });
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.mine ? 'Votre numéro' : 'Nouveau contact',
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            widget.mine
                ? 'Ceux qui ont déjà votre numéro vous trouveront sur COLOMBE. Il n’est montré à personne d’autre.'
                : 'Si cette personne a donné son numéro à COLOMBE, elle apparaît tout de suite. Sinon, elle apparaîtra dès qu’elle le fera.',
            style: const TextStyle(color: Nuit.soft),
          ),
          const SizedBox(height: 16),
          if (!widget.mine) ...[
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: tr('Nom'),
                prefixIcon: const Icon(Icons.person_outline_rounded),
                counterText: tr(''),
              ),
            ),
            const SizedBox(height: 12),
          ],
          DropdownButton<String>(
            value: _country,
            isExpanded: true,
            items: [
              for (final country in _countries)
                DropdownMenuItem(
                  value: country['code'].toString(),
                  child: Text('${country['name']} (${country['dial_code']})'),
                ),
            ],
            onChanged: (value) => setState(() => _country = value ?? _country),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            autofillHints: widget.mine
                ? const [AutofillHints.telephoneNumber]
                : null,
            onSubmitted: (_) => _busy ? null : _save(),
            decoration: InputDecoration(
              labelText: tr('Numéro de téléphone'),
              hintText: tr('0812 345 678'),
              prefixIcon: const Icon(Icons.phone_outlined),
              errorText: tr(_error),
              errorMaxLines: 2,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Enregistrer'),
            ),
          ),
          if (widget.mine && widget.current != null)
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await widget.setMine(null);
                        return const PhoneContact(name: '', phone: '');
                      }),
                child: const Text('Retirer mon numéro'),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Dit si la personne enregistrée est déjà sur COLOMBE.
Future<PhoneContact?> addPhoneContact(BuildContext context) async {
  final contact = await showPhoneSheet(context);
  if (contact != null && context.mounted) {
    showMsg(
      context,
      contact.people.isEmpty
          ? '${contact.name} n’est pas encore sur COLOMBE. Le contact est gardé.'
          : '${contact.name} est sur COLOMBE !',
    );
  }
  return contact;
}

/// Retrouve d'un coup les personnes du répertoire, après un accord clair.
Future<bool> importPhoneContacts(BuildContext context) async {
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Retrouver vos contacts ?'),
      content: const Text(
        'COLOMBE lit les noms et les numéros de votre répertoire, et les garde pour vous montrer qui est inscrit, maintenant et plus tard. Personne d’autre ne les voit. Vous pouvez tout effacer dans Contacts.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Non merci'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Continuer'),
        ),
      ],
    ),
  );
  if (sure != true || !context.mounted) return false;
  try {
    final rows = await readContacts();
    if (rows == null) {
      if (context.mounted) showMsg(context, 'Aucun contact partagé.');
      return false;
    }
    final found = await PhoneService.import(rows);
    if (context.mounted) {
      showMsg(context, switch (found) {
        0 => 'Aucun de vos contacts n’est encore sur COLOMBE.',
        1 => '1 de vos contacts est sur COLOMBE.',
        _ => '$found de vos contacts sont sur COLOMBE.',
      });
    }
    return true;
  } catch (error) {
    if (context.mounted) {
      showMsg(context, PhoneService.friendlyError(error), isError: true);
    }
    return false;
  }
}

/// Tous mes contacts : ceux qui sont sur COLOMBE d'abord, puis ceux à inviter.
class PhoneContactsPage extends StatefulWidget {
  const PhoneContactsPage({
    super.key,
    this.load = PhoneService.contacts,
    this.mine = PhoneService.mine,
  });
  final Future<List<PhoneContact>> Function() load;
  final Future<String?> Function() mine;

  @override
  State<PhoneContactsPage> createState() => _PhoneContactsPageState();
}

class _PhoneContactsPageState extends State<PhoneContactsPage> {
  List<PhoneContact>? _contacts;
  String? _mine;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final mine = await widget.mine();
      final contacts = await widget.load();
      if (mounted) {
        setState(() {
          _mine = mine;
          _contacts = contacts;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _setMine() async {
    if (await showPhoneSheet(context, mine: true, current: _mine) != null) {
      await _load();
    }
  }

  Future<void> _import() async {
    if (await importPhoneContacts(context)) await _load();
  }

  Future<void> _clear() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Effacer tous vos contacts ?'),
        content: const Text(
          'COLOMBE oublie les noms et les numéros enregistrés. Vos discussions restent.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Tout effacer'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await PhoneService.clear();
      await _load();
    } catch (error) {
      if (mounted) {
        showMsg(context, PhoneService.friendlyError(error), isError: true);
      }
    }
  }

  Future<void> _add() async {
    if (await addPhoneContact(context) != null) await _load();
  }

  Future<void> _invite(PhoneContact contact) async {
    String username = '';
    try {
      username = await ContactService.myUsername() ?? '';
    } catch (_) {
      // L'invitation part quand même.
    }
    final link = Uri.https('wa.me', '/${contact.phone.substring(1)}', {
      'text': ContactService.invitation(username),
    });
    try {
      if (await launchUrl(link, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Pas d'application pour ouvrir le lien.
    }
    if (mounted) {
      showMsg(context, 'WhatsApp ne s’ouvre pas ici.', isError: true);
    }
  }

  Future<void> _remove(PhoneContact contact) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Retirer ${contact.name} ?'),
        content: const Text('Vos discussions restent.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await PhoneService.remove(contact.phone);
      await _load();
    } catch (error) {
      if (mounted) {
        showMsg(context, PhoneService.friendlyError(error), isError: true);
      }
    }
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
    child: Text(
      text,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final contacts = _contacts;
    final here = [...?contacts?.where((c) => c.people.isNotEmpty)];
    final away = [...?contacts?.where((c) => c.people.isEmpty)];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts'),
        actions: [
          if (contacts != null && contacts.isNotEmpty)
            PopupMenuButton<int>(
              onSelected: (_) => _clear(),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 0,
                  child: Text('Effacer tous mes contacts'),
                ),
              ],
            ),
        ],
      ),
      floatingActionButton: GradientAction(
        icon: Icons.person_add_alt_1_rounded,
        size: 58,
        radius: 19,
        tooltip: tr('Nouveau contact'),
        onPressed: _add,
      ),
      body: _failed
          ? Center(
              child: FilledButton(
                onPressed: _load,
                child: const Text('Réessayer'),
              ),
            )
          : contacts == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 100),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: GlowRow(
                    icon: Icons.phone_rounded,
                    color: Nuit.bleu,
                    title: _mine ?? 'Ajouter mon numéro',
                    subtitle: _mine == null
                        ? 'Pour que vos proches vous trouvent'
                        : 'Votre numéro. Toucher pour le changer.',
                    onTap: _setMine,
                  ),
                ),
                if (canReadContacts)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: GlowRow(
                      icon: Icons.contacts_rounded,
                      color: Nuit.vert,
                      title: 'Retrouver mes contacts',
                      subtitle: 'Avec le répertoire de ce téléphone',
                      onTap: _import,
                    ),
                  ),
                if (contacts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'Ajoutez le numéro d’une personne avec le bouton en bas. Si elle est sur COLOMBE, elle apparaît ici.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Nuit.soft),
                    ),
                  ),
                if (here.isNotEmpty) _title('Sur COLOMBE'),
                for (final contact in here)
                  for (final person in contact.people)
                    PhonePersonTile(
                      contact: contact,
                      person: person,
                      onLongPress: () => _remove(contact),
                    ),
                if (away.isNotEmpty) _title('À inviter'),
                for (final contact in away)
                  ListTile(
                    contentPadding: const EdgeInsets.only(left: 14, right: 10),
                    minVerticalPadding: 10,
                    leading: ColombeAvatar(name: contact.name, radius: 28),
                    title: Text.user(
                      contact.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                      ),
                    ),
                    subtitle: Text(
                      contact.phone,
                      style: const TextStyle(color: Nuit.soft, fontSize: 15),
                    ),
                    trailing: TextButton(
                      onPressed: () => _invite(contact),
                      child: const Text('Inviter'),
                    ),
                    onLongPress: () => _remove(contact),
                  ),
              ],
            ),
    );
  }
}

/// Une personne trouvée par son numéro : mon nom pour elle, puis le sien.
class PhonePersonTile extends StatelessWidget {
  const PhonePersonTile({
    super.key,
    required this.contact,
    required this.person,
    this.onLongPress,
  });
  final PhoneContact contact;
  final Map<String, dynamic> person;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final own = person['display_name']?.toString() ?? 'Membre';
    void write() =>
        openPrivateChat(context, userId: person['id'].toString(), name: own);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 14, right: 10),
      minVerticalPadding: 10,
      leading: ColombeAvatar(
        name: own,
        radius: 28,
        opens: true,
        photoUrl: person['avatar_url']?.toString(),
        design: person['avatar_design'] as int?,
      ),
      title: Text.user(
        contact.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
      ),
      subtitle: Text(
        own == contact.name ? 'Sur COLOMBE' : 'Sur COLOMBE : $own',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Nuit.soft, fontSize: 15),
      ),
      trailing: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: Nuit.raised,
          foregroundColor: Nuit.text,
          minimumSize: const Size(64, 38),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        onPressed: write,
        child: const Text('Écrire'),
      ),
      onTap: write,
      onLongPress: onLongPress,
    );
  }
}

/// Une personne proposée, avec la raison.
class SuggestionCard extends StatelessWidget {
  const SuggestionCard({
    super.key,
    required this.person,
    required this.onWrite,
    required this.onHide,
  });
  final Map<String, dynamic> person;
  final VoidCallback onWrite, onHide;

  @override
  Widget build(BuildContext context) {
    final name = person['display_name']?.toString() ?? 'Membre';
    return Container(
      width: 152,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: Nuit.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Nuit.line),
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 16, 10, 10),
            child: Column(
              children: [
                ColombeAvatar(
                  name: name,
                  radius: 32,
                  photoUrl: person['avatar_url']?.toString(),
                  design: person['avatar_design'] as int?,
                ),
                const SizedBox(height: 10),
                Text.user(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  person['reason']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Nuit.soft, fontSize: 12.5),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: const Color(0x3D4B7BFF),
                      foregroundColor: Nuit.text,
                      minimumSize: const Size(64, 38),
                    ),
                    onPressed: onWrite,
                    child: const Text('Écrire'),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              tooltip: tr('Ne plus proposer $name'),
              visualDensity: VisualDensity.compact,
              onPressed: onHide,
              icon: const Icon(Icons.close_rounded, size: 18, color: Nuit.soft),
            ),
          ),
        ],
      ),
    );
  }
}

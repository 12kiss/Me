import 'dart:async';

import 'package:flutter/services.dart';

import '../ui.dart';

import 'package:url_launcher/url_launcher.dart';

import '../services/contact_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/colombe_avatar.dart';
import '../widgets/nuit.dart';
import 'people_listing.dart';

/// Cherche une personne. Renvoie celle à qui l'on peut écrire tout de suite.
/// Pour un inconnu, propose d'envoyer une demande.
class FindPeoplePage extends StatefulWidget {
  const FindPeoplePage({
    super.key,
    this.find = ContactService.find,
    this.request = ContactService.request,
    this.myUsername = ContactService.myUsername,
    this.near = ContactService.near,
    this.listing = ContactService.myListing,
  });
  final Future<Listing> Function() listing;
  final Future<List<Map<String, dynamic>>> Function(String query) near;
  final Future<String?> Function() myUsername;
  final Future<List<Map<String, dynamic>>> Function(String query) find;
  final Future<String> Function(String userId, String message) request;

  @override
  State<FindPeoplePage> createState() => _FindPeoplePageState();
}

class _FindPeoplePageState extends State<FindPeoplePage> {
  Timer? _delay;
  String _query = '';
  int _search = 0;
  List<Map<String, dynamic>>? _people;
  bool _failed = false;
  String? _mine;
  Listing? _listing;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadMine());
    unawaited(_loadListing());
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final search = ++_search;
    try {
      final query = _query;
      final known = await widget.find(query);
      var near = const <Map<String, dynamic>>[];
      try {
        near = await widget.near(query);
      } catch (_) {
        // Les contacts et l'école s'affichent quand même.
      }
      if (!mounted || search != _search) return;
      final ids = {for (final person in known) person['id']};
      final people = [
        ...known,
        for (final person in near)
          if (!ids.contains(person['id'])) person,
      ];
      setState(() {
        _people = people;
        _failed = false;
      });
    } catch (_) {
      if (mounted && search == _search) setState(() => _failed = true);
    }
  }

  Future<void> _loadListing() async {
    try {
      final listing = await widget.listing();
      if (mounted) setState(() => _listing = listing);
    } catch (_) {
      // La recherche marche aussi sans cette information.
    }
  }

  Future<void> _choose(Listing listing) async {
    if (!await showListingSheet(context, listing)) return;
    await _loadListing();
    await _load();
  }

  Future<void> _loadMine() async {
    try {
      final mine = await widget.myUsername();
      if (mounted) setState(() => _mine = mine);
    } catch (_) {
      // La recherche marche aussi sans cette carte.
    }
  }

  Future<void> _copyInvitation(String username) async {
    await Clipboard.setData(
      ClipboardData(text: ContactService.invitation(username)),
    );
    if (mounted) {
      showMsg(context, 'Invitation copiée. Collez-la dans un message.');
    }
  }

  Future<void> _sendInvitation(String username) async {
    final link = Uri.https('wa.me', '/', {
      'text': ContactService.invitation(username),
    });
    var opened = false;
    try {
      opened = await launchUrl(link, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened) await _copyInvitation(username);
  }

  Widget _inviteCard(String username) => GlowCard(
    color: Nuit.violet,
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Votre nom d’utilisateur',
          style: TextStyle(color: Nuit.soft, fontSize: 13),
        ),
        SelectableText(
          '@$username',
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text('Donnez-le à un ami : il vous trouvera avec.'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => _sendInvitation(username),
              icon: const Icon(Icons.send_rounded, size: 18),
              label: const Text('Inviter par WhatsApp'),
            ),
            OutlinedButton.icon(
              onPressed: () => _copyInvitation(username),
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copier'),
            ),
          ],
        ),
      ],
    ),
  );

  void _changed(String value) {
    setState(() => _query = value);
    _delay?.cancel();
    _delay = Timer(const Duration(milliseconds: 350), () => unawaited(_load()));
  }

  Future<void> _open(Map<String, dynamic> person) async {
    if (relationOf(person) != Relation.stranger) {
      Navigator.pop(context, person);
      return;
    }
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _RequestDialog(name: person['display_name'].toString()),
    );
    if (message == null || !mounted) return;
    try {
      final result = await widget.request(person['id'].toString(), message);
      if (!mounted) return;
      if (result == 'sent') {
        showMsg(
          context,
          'Demande envoyée. Vous pourrez parler si la personne accepte.',
        );
      } else {
        Navigator.pop(context, person);
      }
    } catch (error) {
      if (mounted) {
        showMsg(context, ContactService.friendlyError(error), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    return Scaffold(
      appBar: AppBar(title: const Text('Nouvelle discussion')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              onChanged: _changed,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: tr('Nom ou @nom d’utilisateur'),
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            ),
          ),
          if (_listing case final listing?
              when !listing.byName && !listing.pupil)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: GlowRow(
                icon: Icons.person_search_rounded,
                color: Nuit.bleu,
                title: 'Chercher par le nom',
                subtitle: 'Activez la recherche pour trouver et être trouvé',
                onTap: () => _choose(listing),
              ),
            ),
          if (_mine != null && _query.trim().isEmpty) _inviteCard(_mine!),
          Expanded(
            child: _failed
                ? Center(
                    child: FilledButton(
                      onPressed: _load,
                      child: const Text('Réessayer'),
                    ),
                  )
                : people == null
                ? const Center(child: CircularProgressIndicator())
                : people.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        _query.trim().isEmpty
                            ? 'Écrivez au moins trois lettres du nom de la personne. Avec votre école, vos camarades et vos enseignants apparaissent ici.'
                            : 'Personne ne correspond. La personne n’a peut-être pas activé la recherche par nom : demandez-lui son nom d’utilisateur ou son numéro.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: people.length,
                    itemBuilder: (context, index) {
                      final person = people[index];
                      final name =
                          person['display_name']?.toString() ?? 'Membre';
                      final username = person['username'];
                      final relation = relationOf(person);
                      return ListTile(
                        leading: ColombeAvatar(
                          name: name,
                          photoUrl: person['avatar_url']?.toString(),
                          design: person['avatar_design'] as int?,
                          radius: 22,
                          opens: true,
                        ),
                        title: Text.user(name),
                        subtitle: Text(
                          [
                            if (username != null) '@$username',
                            switch (relation) {
                              Relation.contact => 'Déjà en discussion',
                              Relation.school => 'Même école',
                              Relation.stranger =>
                                person['city']?.toString() ??
                                    'Demande nécessaire',
                            },
                          ].join(' · '),
                        ),
                        trailing: Icon(
                          relation == Relation.stranger
                              ? Icons.person_add_alt_1_outlined
                              : Icons.chat_bubble_outline_rounded,
                        ),
                        onTap: () => _open(person),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Demande un petit mot de présentation avant d'écrire à une personne.
Future<String?> askContactMessage(BuildContext context, String name) =>
    showDialog<String>(
      context: context,
      builder: (_) => _RequestDialog(name: name),
    );

class _RequestDialog extends StatefulWidget {
  const _RequestDialog({required this.name});
  final String name;

  @override
  State<_RequestDialog> createState() => _RequestDialogState();
}

class _RequestDialogState extends State<_RequestDialog> {
  final _message = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _send() {
    final error = ContactService.messageError(_message.text);
    if (error != null) {
      setState(() => _error = error);
    } else {
      Navigator.pop(context, _message.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Écrire à ${widget.name} ?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'C’est votre première discussion. La personne choisit d’accepter ou non.',
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _message,
          autofocus: true,
          maxLength: 200,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: InputDecoration(
            labelText: tr('Présentez-vous'),
            errorText: tr(_error),
            errorMaxLines: 3,
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: _send, child: const Text('Envoyer la demande')),
    ],
  );
}

class ContactRequestsPage extends StatefulWidget {
  const ContactRequestsPage({
    super.key,
    this.load = ContactService.received,
    this.answer = ContactService.answer,
  });
  final Future<List<ContactRequest>> Function() load;
  final Future<String?> Function(String id, RequestAnswer answer) answer;

  @override
  State<ContactRequestsPage> createState() => _ContactRequestsPageState();
}

class _ContactRequestsPageState extends State<ContactRequestsPage> {
  late Future<List<ContactRequest>> _requests = widget.load();
  bool _busy = false;

  Future<void> _answer(ContactRequest request, RequestAnswer answer) async {
    if (answer == RequestAnswer.report) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Bloquer et signaler ${request.name} ?'),
          content: const Text(
            'La personne ne pourra plus vous contacter. La direction de COLOMBE verra sa demande. En cas de danger, parlez-en tout de suite à un adulte de confiance.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Bloquer et signaler'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await widget.answer(request.id, answer);
      if (mounted) {
        showMsg(context, switch (answer) {
          RequestAnswer.accept =>
            'Demande acceptée. La discussion est dans vos messages.',
          RequestAnswer.decline =>
            'Demande refusée. La personne n’est pas prévenue.',
          RequestAnswer.report => 'Personne bloquée et signalée.',
        });
      }
    } catch (error) {
      if (mounted) {
        showMsg(context, ContactService.friendlyError(error), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _requests = widget.load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Demandes de discussion')),
    body: FutureBuilder<List<ContactRequest>>(
      future: _requests,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: FilledButton(
              onPressed: () => setState(() => _requests = widget.load()),
              child: const Text('Réessayer'),
            ),
          );
        }
        final requests = snapshot.data;
        if (requests == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                requests.isEmpty ? 'Aucune demande pour le moment.' : 'Ces personnes ne sont pas dans votre école. Acceptez seulement si vous les connaissez.',
              ),
            ),
            for (final request in requests)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.user(
                        request.name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (request.username != null)
                        Text('@${request.username}'),
                      const SizedBox(height: 8),
                      Text.user(request.message),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _answer(request, RequestAnswer.accept),
                            child: const Text('Accepter'),
                          ),
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => _answer(request, RequestAnswer.decline),
                            child: const Text('Refuser'),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _answer(request, RequestAnswer.report),
                            child: const Text('Bloquer et signaler'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

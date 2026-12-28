import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

enum Relation { contact, school, stranger }

Relation relationOf(Map<String, dynamic> person) =>
    switch (person['relation']) {
      'contact' => Relation.contact,
      'school' => Relation.school,
      _ => Relation.stranger,
    };

class ContactRequest {
  final String id;
  final String name;
  final String? username;
  final String message;

  const ContactRequest({
    required this.id,
    required this.name,
    required this.message,
    this.username,
  });

  factory ContactRequest.fromMap(Map<String, dynamic> row) => ContactRequest(
    id: row['id'].toString(),
    name: row['name']?.toString() ?? 'Membre',
    username: row['username']?.toString(),
    message: row['message']?.toString() ?? '',
  );
}

/// Peut-on me trouver en écrivant mon nom ?
class Listing {
  const Listing({
    this.byName = false,
    this.pupil = false,
    this.city,
    this.country,
  });
  factory Listing.fromMap(Map<String, dynamic> row) => Listing(
    byName: row['by_name'] == true,
    pupil: row['pupil'] == true,
    city: row['city']?.toString(),
    country: row['country']?.toString(),
  );

  final bool byName, pupil;

  /// La ville choisie autrefois : elle sert encore pour la météo.
  final String? city, country;
}

enum RequestAnswer { accept, decline, report }

class ContactService {
  /// Mes contacts, mon école, et tous ceux qui acceptent d'être trouvés par leur nom.
  static Future<List<Map<String, dynamic>>> find(String query) async => [
    for (final row in await supabase.rpc(
      'colombe_find_people',
      params: {'p_query': query},
    ) as List)
      Map<String, dynamic>.from(row as Map),
  ];

  static Future<Listing> myListing() async => Listing.fromMap(
    Map<String, dynamic>.from(await supabase.rpc('colombe_my_listing') as Map),
  );

  /// Ne plus être trouvé par son nom.
  static Future<void> hideMyName() => supabase.rpc(
    'colombe_set_listing',
    params: {
      'p_visible': false,
      'p_city': '',
      'p_country': '',
      'p_adult': false,
    },
  );

  /// Être trouvé par son nom.
  static Future<void> setFindable({required bool adult}) =>
      supabase.rpc('colombe_set_findable', params: {'p_adult': adult});

  /// « Vous connaissez peut-être » : même classe, école, groupe, ou amis en commun.
  static Future<List<Map<String, dynamic>>> suggestions() async => [
    for (final row in await supabase.rpc('colombe_suggestions') as List)
      Map<String, dynamic>.from(row as Map),
  ];

  static Future<void> hideSuggestion(String userId) =>
      supabase.rpc('colombe_hide_suggestion', params: {'p_user': userId});

  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[A-Za-z]{2,}$');

  /// Par le nom, le @nom, ou l'adresse e-mail entière.
  static Future<List<Map<String, dynamic>>> search(String query) async {
    if (!_email.hasMatch(query.trim())) return find(query);
    return [
      for (final row in await supabase.rpc(
        'colombe_find_email',
        params: {'p_email': query.trim()},
      ) as List)
        Map<String, dynamic>.from(row as Map),
    ];
  }

  /// Vrai si l'on peut écrire tout de suite ; faux s'il faut une demande.
  static Future<bool> open(String userId) async {
    try {
      await supabase.rpc(
        'create_direct_conversation',
        params: {'other_user_id': userId},
      );
      return true;
    } catch (error) {
      if ('$error'.contains('request_needed')) return false;
      rethrow;
    }
  }

  /// Une discussion ouverte par un inconnu, encore sans réponse.
  static Future<({bool fresh, bool mine})> talk(String conversationId) async {
    final row = await supabase.rpc(
      'colombe_talk',
      params: {'p_conversation': conversationId},
    ) as Map;
    return (fresh: row['new'] == true, mine: row['mine'] == true);
  }

  /// accept, block ou report.
  static Future<void> answerTalk(String conversationId, String action) =>
      supabase.rpc(
        'colombe_talk_answer',
        params: {'p_conversation': conversationId, 'p_action': action},
      );

  /// Les communautés à moi, et celles qui se montrent dans la recherche.
  static Future<List<Map<String, dynamic>>> communities(String query) async => [
    for (final row in await supabase.rpc(
      'colombe_find_communities',
      params: {'p_query': query},
    ) as List)
      Map<String, dynamic>.from(row as Map),
  ];

  /// Mon nom d'utilisateur, à donner pour être retrouvé.
  static Future<String?> myUsername() async {
    final row = await supabase
        .from('profiles')
        .select('username')
        .eq('id', supabase.auth.currentUser!.id)
        .maybeSingle();
    return row?['username']?.toString();
  }

  static String invitation(String username) =>
      'Écris-moi sur COLOMBE ! Ouvre https://colombeapp.com/app/ et crée ton compte. '
      'Ensuite, touche +, puis « Nouvelle discussion », et cherche @$username';

  static Future<List<Map<String, dynamic>>> known() async => [
    for (final person in await find(''))
      if (relationOf(person) != Relation.stranger) person,
  ];

  /// 'direct', 'accepted' ou 'sent'.
  static Future<String> request(String userId, String message) async =>
      (await supabase.rpc(
        'colombe_request_contact',
        params: {'p_user': userId, 'p_message': message},
      )).toString();

  static Future<List<ContactRequest>> received() async => [
    for (final row in await supabase.rpc('colombe_contact_requests') as List)
      ContactRequest.fromMap(Map<String, dynamic>.from(row as Map)),
  ];

  /// Renvoie la discussion ouverte si la demande est acceptée.
  static Future<String?> answer(String id, RequestAnswer answer) async =>
      (await supabase.rpc(
        'colombe_answer_request',
        params: {'p_id': id, 'p_action': answer.name},
      ))?.toString();

  static Future<bool> canPost(String conversationId) async {
    try {
      return await supabase.rpc(
            'colombe_can_post',
            params: {'p_conversation': conversationId},
          ) !=
          false;
    } catch (_) {
      return true; // Le serveur refusera lui-même si besoin.
    }
  }

  static String? messageError(String value) {
    final text = value.trim();
    if (text.isEmpty) return 'Présentez-vous en une phrase.';
    if (text.length > 200) return '200 caractères au maximum.';
    if (RegExp(
          r'(https?:|www\.|@|\.(com|net|org|me|io|cd|fr)\b)',
          caseSensitive: false,
        ).hasMatch(text) ||
        RegExp(r'\d{7,}').hasMatch(text.replaceAll(RegExp(r'[\s.\-()]'), ''))) {
      return 'Pas de lien, d’adresse ni de numéro dans une demande.';
    }
    return null;
  }

  static String friendlyError(Object error) {
    final text = error is PostgrestException ? error.message : '$error';
    if (text.contains('request_no_links')) {
      return 'Pas de lien, d’adresse ni de numéro dans une demande.';
    }
    if (text.contains('too_many_requests')) {
      return 'Vous avez envoyé 10 demandes aujourd’hui. Réessayez demain.';
    }
    if (text.contains('too_many_talks')) {
      return 'Vous avez écrit à 20 nouvelles personnes aujourd’hui. Réessayez demain.';
    }
    if (text.contains('request_closed')) {
      return 'Cette demande n’est plus disponible.';
    }
    if (text.contains('adults_only')) {
      return 'La recherche par nom est réservée aux personnes de 18 ans ou plus.';
    }
    if (text.contains('recipient_unavailable')) {
      return 'Cette personne n’est pas disponible.';
    }
    return 'Action impossible. Vérifiez votre connexion.';
  }
}

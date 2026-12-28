import '../ui.dart';

/// « As-tu 18 ans ou plus ? » : vrai, faux, ou null si la personne n'a rien dit.
Future<bool?> askAdult(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('As-tu 18 ans ou plus ?'),
    content: const Text(
      'Si oui, les gens te trouvent en écrivant ton nom dans la recherche. Ton numéro et ton e-mail restent cachés. Avant 18 ans, seule ton école te voit.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Non'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Oui, 18 ans ou plus'),
      ),
    ],
  ),
);

import '../services/language_service.dart';
import '../ui.dart';
import 'nuit.dart';

/// Choisir la langue. On dit la vérité : certaines ne traduisent encore que
/// les menus.
Future<void> showLanguages(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .75,
      child: ListView(
        children: [
          for (final (title, whole) in const [
            ('Toute l’application', true),
            ('Menus seulement', false),
          ]) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
            ),
            for (final language in LanguageService.languages.entries)
              if (LanguageService.complete.contains(language.key) == whole)
                ListTile(
                  title: Text.user(language.value),
                  trailing: language.key == LanguageService.code.value
                      ? const Icon(Icons.check_rounded, color: Nuit.aqua)
                      : null,
                  onTap: () {
                    LanguageService.setLanguage(language.key);
                    Navigator.pop(context);
                  },
                ),
          ],
        ],
      ),
    ),
  ),
);

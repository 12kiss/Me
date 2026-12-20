import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Add reviewed translations here when another language is ready.
class LanguageService {
  static final locale = ValueNotifier(const Locale('fr'));
  static const languages = {'fr': 'Français', 'en': 'English'};
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString('colombe_language');
    if (languages.containsKey(code)) locale.value = Locale(code!);
  }

  static Future<void> setLanguage(String code) async {
    if (!languages.containsKey(code)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('colombe_language', code);
    locale.value = Locale(code);
  }
}

String translate(BuildContext context, String french) =>
    Localizations.localeOf(context).languageCode == 'en'
    ? (_english[french] ?? french)
    : french;

const _english = <String, String>{
  'Thème': 'Theme',
  'Bleu nuit premium': 'Midnight blue',
  'Académie moderne': 'Modern academy',
  'Communauté africaine': 'African community',
  'Établissements': 'Schools',
  'Adhésions, classes et espace pédagogique':
      'Memberships, classes and learning',
  'Messages & groupes': 'Messages & groups',
  'Conversations privées et groupe COLOMBE':
      'Private conversations and the COLOMBE group',
  'Appels & réunions': 'Calls & meetings',
  'Appels audio, vidéo et réunions': 'Audio calls, video calls and meetings',
  'Partage d’écran': 'Screen sharing',
  'Présenter et collaborer en direct': 'Present and collaborate live',
  'Cours & PDF': 'Courses & PDF',
  'Bibliothèque de cours et exercices': 'Course library and exercises',
  'Agenda scolaire': 'School calendar',
  'Organiser les études et les activités': 'Organize studies and activities',
  'COLOMBE IA': 'COLOMBE AI',
  'Un assistant pour apprendre et travailler':
      'An assistant for learning and work',
  'Fichiers': 'Files',
  'Envoyer, recevoir et retrouver des documents':
      'Send, receive and find documents',
  'Mode hors connexion': 'Offline mode',
  'Consulter les contenus sans Internet': 'View content without Internet',
  'Vos outils': 'Your tools',
  'Mon profil': 'My profile',
  'Déconnexion': 'Sign out',
  'DISPONIBLE': 'AVAILABLE',
  'À CONSTRUIRE': 'PLANNED',
  'Se connecter': 'Sign in',
  'Créer mon compte': 'Create my account',
  'Pas encore de compte ? Créer un compte': 'New here? Create an account',
  'J’ai déjà un compte · Se connecter': 'I have an account · Sign in',
  'Adresse e-mail': 'Email address',
  'Mot de passe': 'Password',
  'Mot de passe oublié': 'Forgot password',
  'Nom affiché': 'Display name',
  'Profil utilisateur': 'User profile',
  'Changer la photo': 'Change photo',
  'Langue': 'Language',
  'Annuler': 'Cancel',
  'Valider': 'Confirm',
  'Établissement actif': 'Active school',
  'Ouvrir mon espace': 'Open my workspace',
  'Rechercher un établissement': 'Find a school',
  'Classe souhaitée': 'Requested class',
  'Demander une adhésion': 'Request membership',
  'Années': 'Academic years',
  'Périodes': 'Terms',
  'Classes': 'Classes',
  'Matières': 'Subjects',
  'Membres': 'Members',
  'Demandes': 'Requests',
  'Bulletins': 'Report cards',
  'Présences': 'Attendance',
  'Remises': 'Submissions',
  'Paiements': 'Payments',
};
